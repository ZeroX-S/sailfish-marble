/* AArch64 RAM handoff for an ABL-passed FDT. No device I/O. */
#include <libfdt.h>
#include <stddef.h>
#include <stdint.h>

#define ALIGNMENT (2UL * 1024 * 1024)
#define FDT_LIMIT ALIGNMENT
#define RANGE_LIMIT 512
#define GIB (1024UL * 1024 * 1024)

struct range {
    uint64_t start;
    uint64_t end;
};

struct result {
    uint64_t kernel;
    uint64_t fdt;
};

/* Fixed-width little-endian fields filled by the host packer. */
const uint64_t shim_parameters[5] __attribute__((section(".shim_parameters"))) = {
    0x6d6172626c657368ULL, 0, 0, 0, 0,
};

extern const unsigned char shim_board_fdt[] __attribute__((visibility("hidden")));
static unsigned char output_fdt[FDT_LIMIT] __attribute__((aligned(8)));
static struct range memory[RANGE_LIMIT], unavailable[RANGE_LIMIT];
static fdt64_t memory_cells[RANGE_LIMIT * 2];
static unsigned int memory_count, unavailable_count;

void *memcpy(void *dest, const void *source, size_t len)
{
    unsigned char *d = dest;
    const unsigned char *s = source;
    for (size_t i = 0; i < len; i++)
        d[i] = s[i];
    return dest;
}

void *memmove(void *dest, const void *source, size_t len)
{
    unsigned char *d = dest;
    const unsigned char *s = source;
    if ((uintptr_t)d <= (uintptr_t)s)
        return memcpy(dest, source, len);
    while (len--)
        d[len] = s[len];
    return dest;
}

void *memset(void *dest, int byte, size_t len)
{
    unsigned char *d = dest;
    for (size_t i = 0; i < len; i++)
        d[i] = (unsigned char)byte;
    return dest;
}

int memcmp(const void *first, const void *second, size_t len)
{
    const unsigned char *a = first, *b = second;
    for (size_t i = 0; i < len; i++)
        if (a[i] != b[i])
            return a[i] - b[i];
    return 0;
}

void *memchr(const void *data, int byte, size_t len)
{
    const unsigned char *p = data;
    for (size_t i = 0; i < len; i++)
        if (p[i] == (unsigned char)byte)
            return (void *)(p + i);
    return NULL;
}

size_t strlen(const char *s)
{
    size_t length = 0;
    while (s[length])
        length++;
    return length;
}

size_t strnlen(const char *s, size_t limit)
{
    const char *end = memchr(s, 0, limit);
    return end ? (size_t)(end - s) : limit;
}

char *strrchr(const char *s, int byte)
{
    const char *last = NULL;
    do {
        if ((unsigned char)*s == (unsigned char)byte)
            last = s;
    } while (*s++);
    return (char *)last;
}

static int add_range(struct range *ranges, unsigned int *count, uint64_t start, uint64_t size)
{
    if (size == 0)
        return 0;
    if (*count >= RANGE_LIMIT || UINT64_MAX - start < size)
        return -1;
    ranges[*count] = (struct range){start, start + size};
    (*count)++;
    return 0;
}

static int add_regs(const void *fdt, int node, struct range *ranges, unsigned int *count)
{
    const fdt64_t *reg;
    int size;

    reg = fdt_getprop(fdt, node, "reg", &size);
    if (!reg)
        return size == -FDT_ERR_NOTFOUND ? 0 : -1;
    if (size < 0 || size % (2 * sizeof(*reg)))
        return -1;
    for (int i = 0; i < size / (int)sizeof(*reg); i += 2)
        if (add_range(ranges, count, fdt64_ld(reg + i), fdt64_ld(reg + i + 1)))
            return -1;
    return 0;
}

static int compatible_cells(const void *fdt, int node)
{
    return fdt_address_cells(fdt, node) == 2 && fdt_size_cells(fdt, node) == 2;
}

static int memory_node(const void *fdt, int node)
{
    int size;
    const char *type = fdt_getprop(fdt, node, "device_type", &size);
    return type && size == 7 && !memcmp(type, "memory", 7);
}

static int collect_unavailable(const void *fdt, int carry_to_board)
{
    uint64_t base, size;
    int root, node, count;

    count = fdt_num_mem_rsv(fdt);
    if (count < 0 || count > RANGE_LIMIT)
        return -1;
    for (int i = 0; i < count; i++) {
        if (fdt_get_mem_rsv(fdt, i, &base, &size) ||
            add_range(unavailable, &unavailable_count, base, size))
            return -1;
        if (carry_to_board && size && fdt_add_mem_rsv(output_fdt, base, size))
            return -1;
    }
    root = fdt_path_offset(fdt, "/reserved-memory");
    if (root == -FDT_ERR_NOTFOUND)
        return 0;
    if (root < 0 || !compatible_cells(fdt, root))
        return -1;
    fdt_for_each_subnode(node, fdt, root) {
        unsigned int prior = unavailable_count;
        int length;
        if (add_regs(fdt, node, unavailable, &unavailable_count))
            return -1;
        if (carry_to_board && fdt_getprop(fdt, node, "no-map", &length)) {
            for (unsigned int i = prior; i < unavailable_count; i++) {
                struct range range = unavailable[i];
                if (fdt_add_mem_rsv(output_fdt, range.start, range.end - range.start))
                    return -1;
            }
        }
    }
    return 0;
}

static int chosen_address(const void *fdt, int chosen, const char *key, uint64_t *address)
{
    int length;
    const void *value = fdt_getprop(fdt, chosen, key, &length);
    if (!value)
        return -1;
    if (length == 8)
        *address = fdt64_ld(value);
    else if (length == 4)
        *address = fdt32_ld(value);
    else
        return -1;
    return 0;
}

static uint64_t align_up(uint64_t value)
{
    if (UINT64_MAX - value < ALIGNMENT - 1)
        return 0;
    return (value + ALIGNMENT - 1) & ~(ALIGNMENT - 1);
}

static int within_ram(uint64_t start, uint64_t end)
{
    for (unsigned int i = 0; i < memory_count; i++)
        if (start >= memory[i].start && end <= memory[i].end)
            return 1;
    return 0;
}

static uint64_t find_space(uint64_t length, uint64_t initrd_start, uint64_t initrd_end)
{
    for (unsigned int i = 0; i < memory_count; i++) {
        uint64_t address = align_up(memory[i].start);
        while (address && address < memory[i].end && length <= memory[i].end - address) {
            uint64_t next = address;
            for (unsigned int j = 0; j < unavailable_count; j++) {
                if (address < unavailable[j].end && address + length > unavailable[j].start)
                    if (next < unavailable[j].end)
                        next = unavailable[j].end;
            }
            if (next == address) {
                uint64_t window_start = (address < initrd_start ? address : initrd_start) & ~(GIB - 1);
                uint64_t window_end = address + length > initrd_end ? address + length : initrd_end;
                if (window_end - window_start <= 32 * GIB)
                    return address;
                break;
            }
            address = align_up(next);
        }
    }
    return 0;
}

static int prepare_tree(const void *abl, uint64_t *initrd_start, uint64_t *initrd_end)
{
    int node, chosen, target_memory = -1;

    if (fdt_check_header(abl) || fdt_totalsize(abl) > FDT_LIMIT || !compatible_cells(abl, 0))
        return -1;
    if (fdt_open_into(shim_board_fdt, output_fdt, sizeof(output_fdt)) ||
        !compatible_cells(output_fdt, 0))
        return -1;
    fdt_for_each_subnode(node, abl, 0)
        if (memory_node(abl, node) && add_regs(abl, node, memory, &memory_count))
            return -1;
    if (!memory_count)
        return -1;
    fdt_for_each_subnode(node, output_fdt, 0) {
        if (memory_node(output_fdt, node)) {
            if (target_memory != -1)
                return -1;
            target_memory = node;
        }
    }
    for (unsigned int i = 0; i < memory_count; i++) {
        memory_cells[i * 2] = cpu_to_fdt64(memory[i].start);
        memory_cells[i * 2 + 1] = cpu_to_fdt64(memory[i].end - memory[i].start);
    }
    if (target_memory < 0 ||
        fdt_setprop(output_fdt, target_memory, "reg", memory_cells, memory_count * 16))
        return -1;

    chosen = fdt_path_offset(abl, "/chosen");
    if (chosen < 0 || chosen_address(abl, chosen, "linux,initrd-start", initrd_start) ||
        chosen_address(abl, chosen, "linux,initrd-end", initrd_end) || *initrd_end <= *initrd_start)
        return -1;
    chosen = fdt_path_offset(output_fdt, "/chosen");
    if (chosen < 0 ||
        fdt_setprop_u64(output_fdt, chosen, "linux,initrd-start", *initrd_start) ||
        fdt_setprop_u64(output_fdt, chosen, "linux,initrd-end", *initrd_end) ||
        fdt_setprop_string(output_fdt, chosen, "marble-fastboot-shim", "abl-initrd-retained"))
        return -1;
    return 0;
}

static void clean_to_poc(uint64_t start, uint64_t length)
{
    uint64_t ctr, line;
    __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
    line = 4UL << ((ctr >> 16) & 15);
    for (uint64_t p = start & ~(line - 1); p < start + length; p += line)
        __asm__ volatile("dc cvac, %0" :: "r"(p) : "memory");
    __asm__ volatile("dsb sy; ic iallu; dsb sy; isb" ::: "memory");
}

struct result shim_prepare(const void *abl, uint64_t stub, uint64_t stub_size)
{
    const volatile uint64_t *parameters = shim_parameters;
    uint64_t prefix = parameters[0], file_size = parameters[1], image_size = parameters[2];
    uint64_t branch_offset = parameters[3], branch_instruction = parameters[4];
    uint64_t initrd_start, initrd_end, image_source, base, fdt, fdt_size;
    struct result failure = {0, 0};

    memory_count = unavailable_count = 0;
    if (parameters[0] > stub || file_size > image_size || image_size > prefix ||
        branch_offset > 4 || prepare_tree(abl, &initrd_start, &initrd_end))
        return failure;
    if (collect_unavailable(output_fdt, 0) || collect_unavailable(abl, 1) ||
        fdt_pack(output_fdt) || !within_ram(initrd_start, initrd_end))
        return failure;
    image_source = stub - prefix;
    fdt_size = fdt_totalsize(output_fdt);
    if (add_range(unavailable, &unavailable_count, image_source, prefix + stub_size) ||
        add_range(unavailable, &unavailable_count, (uint64_t)abl, fdt_totalsize(abl)) ||
        add_range(unavailable, &unavailable_count, initrd_start, initrd_end - initrd_start))
        return failure;
    base = find_space(image_size + fdt_size, initrd_start, initrd_end);
    if (!base)
        return failure;
    fdt = base + image_size;
    memcpy((void *)base, (const void *)image_source, file_size);
    *(uint32_t *)(base + branch_offset) = branch_instruction;
    *(uint64_t *)(base + 16) = image_size;
    memcpy((void *)fdt, output_fdt, fdt_size);
    clean_to_poc(base, file_size);
    clean_to_poc(fdt, fdt_size);
    return (struct result){base, fdt};
}
