#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/fs.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

enum {
    LBA_SIZE = 4096,
    LBA_COUNT = 557056,
    FIRST_USABLE = 6,
    LAST_USABLE = 557050,
    PRIMARY_HEADER = 1,
    PRIMARY_TABLE = 2,
    BACKUP_HEADER = LBA_COUNT - 1,
    BACKUP_TABLE = LAST_USABLE + 1,
    HEADER_SIZE = 92,
    ENTRY_SIZE = 128,
    ENTRY_COUNT = 96,
    TABLE_SIZE = ENTRY_SIZE * ENTRY_COUNT,
    HEADER_CRC = 16,
    DISK_GUID = 56,
    TABLE_CRC = 88,
    ENTRY_ATTRIBUTES = 48,
    BOOT_AB_BYTE = 6, /* Bits 48–55 within the attributes field. */
    ENTRY_NAME = 56,
};

#define DISK_BYTES ((uint64_t)LBA_SIZE * LBA_COUNT)
#define ACTIVE (UINT64_C(1) << 50)
#define SUCCESSFUL (UINT64_C(1) << 54)
#define UNBOOTABLE (UINT64_C(1) << 55)

struct gpt_copy {
    uint8_t header[LBA_SIZE];
    uint8_t entries[TABLE_SIZE];
};

struct gpt {
    struct gpt_copy primary;
    struct gpt_copy backup;
    size_t boot_offset[2];
    bool primary_valid;
    bool backup_array_crc_mismatch;
};

enum gpt_state { GPT_INVALID, GPT_CONSISTENT, GPT_STALE_BACKUP };

static uint32_t get32(const uint8_t *p)
{
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 |
           (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static uint64_t get64(const uint8_t *p)
{
    return get32(p) | (uint64_t)get32(p + 4) << 32;
}

static void put32(uint8_t *p, uint32_t v)
{
    for (unsigned i = 0; i < 4; i++)
        p[i] = (uint8_t)(v >> (8 * i));
}

static uint32_t crc32(const uint8_t *p, size_t len)
{
    uint32_t crc = UINT32_MAX;
    while (len--) {
        crc ^= *p++;
        for (unsigned i = 0; i < 8; i++)
            crc = (crc >> 1) ^ ((crc & 1) ? UINT32_C(0xedb88320) : 0);
    }
    return ~crc;
}

static int read_at(int fd, void *buf, size_t len, off_t offset)
{
    ssize_t n = TEMP_FAILURE_RETRY(pread(fd, buf, len, offset));
    if (n >= 0 && (size_t)n != len)
        errno = EIO;
    return n == (ssize_t)len ? 0 : -1;
}

static int write_lba(int fd, const uint8_t *buf, off_t lba)
{
    ssize_t n = TEMP_FAILURE_RETRY(pwrite(fd, buf, LBA_SIZE, lba * LBA_SIZE));
    if (n >= 0 && n != LBA_SIZE)
        errno = EIO;
    return n == LBA_SIZE ? 0 : -1;
}

static bool valid_geometry(int fd, bool explicit_device)
{
    struct stat st;
    uint64_t bytes;
    int logical_size;

    if (fstat(fd, &st) < 0) {
        perror("stat device");
        return false;
    }
    if (S_ISBLK(st.st_mode)) {
        if (ioctl(fd, BLKSSZGET, &logical_size) < 0 ||
            ioctl(fd, BLKGETSIZE64, &bytes) < 0) {
            perror("read block geometry");
            return false;
        }
    } else if (explicit_device && S_ISREG(st.st_mode)) {
        logical_size = LBA_SIZE;
        bytes = (uint64_t)st.st_size;
    } else {
        fprintf(stderr, "expected a block device or an explicit offline image\n");
        return false;
    }
    if (logical_size != LBA_SIZE || bytes != DISK_BYTES) {
        fprintf(stderr, "unexpected geometry: logical block size %d, bytes %" PRIu64
                        " (expected %d and %" PRIu64 ")\n",
                logical_size, bytes, LBA_SIZE, DISK_BYTES);
        return false;
    }
    return true;
}

/* Return header validity separately from the partition-array CRC. */
static bool read_copy(int fd, struct gpt_copy *copy, bool backup, bool *array_crc_mismatch)
{
    const char *name = backup ? "backup" : "primary";
    off_t header_lba = backup ? BACKUP_HEADER : PRIMARY_HEADER;
    off_t table_lba = backup ? BACKUP_TABLE : PRIMARY_TABLE;
    uint8_t *h = copy->header;

    *array_crc_mismatch = false;
    if (read_at(fd, h, LBA_SIZE, header_lba * LBA_SIZE) < 0 ||
        read_at(fd, copy->entries, TABLE_SIZE, table_lba * LBA_SIZE) < 0) {
        fprintf(stderr, "%s GPT read: %s\n", name, strerror(errno));
        return false;
    }
    if (memcmp(h, "EFI PART", 8) != 0) {
        fprintf(stderr, "%s GPT signature is invalid\n", name);
        return false;
    }
    if (get32(h + 8) != 0x10000 || get32(h + 12) != HEADER_SIZE ||
        get32(h + 20) != 0 || get64(h + 24) != (uint64_t)header_lba ||
        get64(h + 32) != (backup ? PRIMARY_HEADER : BACKUP_HEADER) ||
        get64(h + 40) != FIRST_USABLE || get64(h + 48) != LAST_USABLE ||
        memcmp(h + DISK_GUID, (uint8_t[16]){0}, 16) == 0 ||
        get64(h + 72) != (uint64_t)table_lba ||
        get32(h + 80) != ENTRY_COUNT || get32(h + 84) != ENTRY_SIZE) {
        fprintf(stderr, "%s GPT header has unexpected geometry or fields\n", name);
        return false;
    }

    uint32_t header_crc = get32(h + HEADER_CRC);
    put32(h + HEADER_CRC, 0);
    uint32_t computed_header = crc32(h, HEADER_SIZE);
    put32(h + HEADER_CRC, header_crc);
    uint32_t table_crc = get32(h + TABLE_CRC);
    uint32_t computed_table = crc32(copy->entries, TABLE_SIZE);
    if (header_crc != computed_header)
        fprintf(stderr, "%s GPT header CRC mismatch: stored %08" PRIx32
                        ", computed %08" PRIx32 "\n", name, header_crc, computed_header);
    *array_crc_mismatch = table_crc != computed_table;
    if (*array_crc_mismatch)
        fprintf(stderr, "%s GPT partition-array CRC mismatch: stored %08" PRIx32
                        ", computed %08" PRIx32 "\n", name, table_crc, computed_table);
    return header_crc == computed_header;
}

static bool find_boot_offsets(struct gpt *gpt)
{
    static const uint8_t names[2][14] = {
        "b\0o\0o\0t\0_\0a", "b\0o\0o\0t\0_\0b",
    };
    gpt->boot_offset[0] = TABLE_SIZE;
    gpt->boot_offset[1] = TABLE_SIZE;
    for (size_t offset = 0; offset < TABLE_SIZE; offset += ENTRY_SIZE) {
        const uint8_t *entry = gpt->primary.entries + offset;
        if (memcmp(entry, (uint8_t[16]){0}, 16) == 0)
            continue;
        uint64_t first = get64(entry + 32);
        uint64_t last = get64(entry + 40);
        if (first < FIRST_USABLE || last > LAST_USABLE || first > last) {
            fprintf(stderr, "GPT entry %zu is outside the usable partition range\n",
                    offset / ENTRY_SIZE + 1);
            return false;
        }
        for (int slot = 0; slot < 2; slot++) {
            if (memcmp(entry + ENTRY_NAME, names[slot], sizeof names[slot]))
                continue;
            if (gpt->boot_offset[slot] != TABLE_SIZE) {
                fprintf(stderr, "duplicate boot_%c GPT entry\n", 'a' + slot);
                return false;
            }
            gpt->boot_offset[slot] = offset + ENTRY_ATTRIBUTES;
        }
    }
    if (gpt->boot_offset[0] == TABLE_SIZE || gpt->boot_offset[1] == TABLE_SIZE) {
        fprintf(stderr, "missing boot_a or boot_b GPT entry\n");
        return false;
    }
    return true;
}

static enum gpt_state read_gpt(int fd, struct gpt *gpt)
{
    bool primary_array_crc_mismatch;
    bool primary_header_valid = read_copy(fd, &gpt->primary, false, &primary_array_crc_mismatch);
    bool backup_header_valid = read_copy(fd, &gpt->backup, true, &gpt->backup_array_crc_mismatch);
    gpt->primary_valid = primary_header_valid && !primary_array_crc_mismatch && find_boot_offsets(gpt);
    if (!gpt->primary_valid || !backup_header_valid)
        return GPT_INVALID;
    if (memcmp(gpt->primary.header + DISK_GUID, gpt->backup.header + DISK_GUID, 16)) {
        fprintf(stderr, "primary and backup GPT disk GUIDs differ\n");
        return GPT_INVALID;
    }

    if (!gpt->backup_array_crc_mismatch) {
        if (!memcmp(gpt->primary.entries, gpt->backup.entries, TABLE_SIZE))
            return GPT_CONSISTENT;
        fprintf(stderr, "primary and backup GPT partition arrays differ\n");
        return GPT_INVALID;
    }

    /* UEFI 5.3.2 recovery from the valid primary, restricted to these two bytes. */
    for (size_t i = 0; i < TABLE_SIZE; i++) {
        if (gpt->primary.entries[i] != gpt->backup.entries[i] &&
            i != gpt->boot_offset[0] + BOOT_AB_BYTE && i != gpt->boot_offset[1] + BOOT_AB_BYTE) {
            fprintf(stderr, "primary and backup GPT partition arrays differ outside boot A/B attribute bytes\n");
            return GPT_INVALID;
        }
    }
    return GPT_STALE_BACKUP;
}

static void print_slot(const struct gpt *gpt, int slot)
{
    uint64_t attr = get64(gpt->primary.entries + gpt->boot_offset[slot]);
    printf("boot_%c priority=%u active=%u tries=%u successful=%u unbootable=%u"
           " attributes=0x%016" PRIx64 "\n", 'a' + slot,
           (unsigned)((attr >> 48) & 3), !!(attr & ACTIVE),
           (unsigned)((attr >> 51) & 7), !!(attr & SUCCESSFUL),
           !!(attr & UNBOOTABLE), attr);
}

static bool write_copy(int fd, struct gpt_copy *copy, bool backup, const uint8_t *entries)
{
    const char *name = backup ? "backup" : "primary";
    off_t header_lba = backup ? BACKUP_HEADER : PRIMARY_HEADER;
    off_t table_lba = backup ? BACKUP_TABLE : PRIMARY_TABLE;

    /* A stale backup may have changed A/B bytes in two different LBAs. */
    for (size_t offset = 0; offset < TABLE_SIZE; offset += LBA_SIZE) {
        if (!memcmp(copy->entries + offset, entries + offset, LBA_SIZE))
            continue;
        if (write_lba(fd, entries + offset, table_lba + (off_t)(offset / LBA_SIZE)) < 0)
            goto write_failed;
        memcpy(copy->entries + offset, entries + offset, LBA_SIZE);
    }
    put32(copy->header + TABLE_CRC, crc32(copy->entries, TABLE_SIZE));
    put32(copy->header + HEADER_CRC, 0);
    put32(copy->header + HEADER_CRC, crc32(copy->header, HEADER_SIZE));

    if (write_lba(fd, copy->header, header_lba) < 0 || TEMP_FAILURE_RETRY(fsync(fd)) < 0)
        goto write_failed;
    return true;

write_failed:
    fprintf(stderr, "%s GPT write or sync failed: %s\n", name, strerror(errno));
    return false;
}

static bool mark_successful(int fd, struct gpt *gpt, int slot, bool allow_inactive, bool repair)
{
    size_t offset = gpt->boot_offset[slot];
    uint64_t attr = get64(gpt->primary.entries + offset);
    if (attr & UNBOOTABLE) {
        fprintf(stderr, "boot_%c is unbootable\n", 'a' + slot);
        return false;
    }
    if (!(attr & ACTIVE) && !allow_inactive) {
        fprintf(stderr, "boot_%c is inactive (use --allow-inactive for a verified slot)\n",
                'a' + slot);
        return false;
    }
    if ((attr & SUCCESSFUL) && !repair) {
        printf("boot_%c already-successful\n", 'a' + slot);
        return true;
    }
    uint8_t entries[TABLE_SIZE];
    memcpy(entries, gpt->primary.entries, sizeof entries);
    entries[offset + BOOT_AB_BYTE] |= (uint8_t)(SUCCESSFUL >> 48);
    if (!write_copy(fd, &gpt->backup, true, entries) ||
        !write_copy(fd, &gpt->primary, false, entries))
        return false;

    struct gpt actual;
    if (read_gpt(fd, &actual) != GPT_CONSISTENT ||
        memcmp(&actual.primary, &gpt->primary, sizeof actual.primary) ||
        memcmp(&actual.backup, &gpt->backup, sizeof actual.backup)) {
        fprintf(stderr, "GPT read-back did not match the expected update\n");
        return false;
    }
    if (repair)
        puts("repaired stale backup GPT");
    printf("boot_%c %s-successful\n", 'a' + slot, (attr & SUCCESSFUL) ? "already" : "marked");
    print_slot(&actual, slot);
    return true;
}

static int parse_slot(const char *value)
{
    if (strcmp(value, "_a") == 0)
        return 0;
    if (strcmp(value, "_b") == 0)
        return 1;
    return -1;
}

static int read_marker(const char *path)
{
    FILE *file = fopen(path, "re");
    if (!file) {
        perror(path);
        return -1;
    }
    /* Four bytes accommodate the suffix, an optional newline and one extra byte. */
    char value[5];
    size_t size = fread(value, 1, sizeof value - 1, file);
    bool error = ferror(file);
    fclose(file);
    if (!error && (size == 2 || (size == 3 && value[2] == '\n'))) {
        value[2] = '\0';
        int slot = parse_slot(value);
        if (slot >= 0)
            return slot;
    }
    fprintf(stderr, "%s: expected _a or _b\n", path);
    return -1;
}

static const char slot_key[] = "androidboot.slot_suffix";

static bool check_slot_value(char *value, int slot, bool *found)
{
    while (isspace((unsigned char)*value))
        value++;
    size_t len = strlen(value);
    while (len && isspace((unsigned char)value[len - 1]))
        value[--len] = '\0';
    if (len >= 2 && value[0] == '"' && value[len - 1] == '"') {
        value[len - 1] = '\0';
        value++;
    }
    *found = true;
    return parse_slot(value) == slot;
}

static bool check_bootconfig_line(char *line, int slot, bool *found)
{
    while (isspace((unsigned char)*line))
        line++;
    size_t key_len = sizeof slot_key - 1;
    if (strncmp(line, slot_key, key_len))
        return true;
    char *p = line + key_len;
    if (*p && *p != '=' && !isspace((unsigned char)*p))
        return true;
    while (isspace((unsigned char)*p))
        p++;
    return *p == '=' && check_slot_value(p + 1, slot, found);
}

static bool check_cmdline(char *line, int slot, bool *found)
{
    size_t key_len = sizeof slot_key - 1;
    char *p = line;
    while (*p) {
        while (isspace((unsigned char)*p))
            p++;
        char *arg = p;
        bool quoted = false;
        while (*p && (quoted || !isspace((unsigned char)*p))) {
            if (*p == '"')
                quoted = !quoted;
            p++;
        }
        if (p == arg)
            break;
        if (quoted)
            return false;
        char *end = p;
        if (*p)
            p++;
        *end = '\0';
        if (*arg == '"' && end[-1] == '"') {
            end[-1] = '\0';
            arg++;
        }
        if (!strncmp(arg, slot_key, key_len)) {
            char separator = arg[key_len];
            if (separator == '\0' ||
                (separator == '=' && !check_slot_value(arg + key_len + 1, slot, found)))
                return false;
        }
    }
    return true;
}

static bool check_kernel_slot(const char *path, bool bootconfig, int slot, bool *found)
{
    FILE *file = fopen(path, "re");
    if (!file) {
        if (errno == ENOENT)
            return true;
        perror(path);
        return false;
    }
    char *line = NULL;
    size_t capacity = 0;
    ssize_t size;
    bool valid = true;
    while ((size = getline(&line, &capacity, file)) >= 0) {
        if ((size_t)size != strlen(line) ||
            !(bootconfig ? check_bootconfig_line(line, slot, found)
                         : check_cmdline(line, slot, found))) {
            fprintf(stderr, "%s: malformed slot argument or disagreement with the slot marker\n",
                    path);
            valid = false;
            break;
        }
    }
    if (valid && !feof(file)) {
        fprintf(stderr, "%s: could not read kernel slot arguments\n", path);
        valid = false;
    }
    free(line);
    fclose(file);
    return valid;
}

static int active_slot(void)
{
    int slot = read_marker("/run/marble-slot-suffix");
    bool found = false;
    if (slot < 0 ||
        !check_kernel_slot("/proc/bootconfig", true, slot, &found) ||
        !check_kernel_slot("/proc/cmdline", false, slot, &found))
        return -1;
    if (!found) {
        fprintf(stderr, "no androidboot.slot_suffix in /proc/bootconfig or /proc/cmdline\n");
        return -1;
    }
    return slot;
}

static void usage(FILE *out)
{
    fprintf(out, "Usage: marble-bootctrl --status [--device PATH]\n"
                 "       marble-bootctrl --mark-successful [--slot _a|_b]"
                 " [--allow-inactive] [--repair-stale-backup] [--device PATH]\n");
}

int main(int argc, char **argv)
{
    bool status = false, mark = false, allow_inactive = false, repair_stale_backup = false;
    const char *device = NULL;
    int slot = -1;
    if (argc == 2 && strcmp(argv[1], "--help") == 0) {
        usage(stdout);
        return 0;
    }
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--status") && !status)
            status = true;
        else if (!strcmp(argv[i], "--mark-successful") && !mark)
            mark = true;
        else if (!strcmp(argv[i], "--allow-inactive") && !allow_inactive)
            allow_inactive = true;
        else if (!strcmp(argv[i], "--repair-stale-backup") && !repair_stale_backup)
            repair_stale_backup = true;
        else if (!strcmp(argv[i], "--slot") && slot < 0 && i + 1 < argc &&
                 (slot = parse_slot(argv[++i])) >= 0)
            continue;
        else if (!strcmp(argv[i], "--device") && !device && i + 1 < argc)
            device = argv[++i];
        else
            goto invalid_usage;
    }
    if (status == mark || (status && (slot >= 0 || allow_inactive || repair_stale_backup)))
        goto invalid_usage;
    if (mark && slot < 0 && (slot = active_slot()) < 0)
        return 1;

    const char *path = device ? device : "/dev/sde";
    int fd = open(path, (mark ? O_RDWR : O_RDONLY) | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) {
        perror(path);
        return 1;
    }
    int result = 1;
    struct gpt gpt;
    /* Hold the lock across validation, any writes and read-back. */
    if (TEMP_FAILURE_RETRY(flock(fd, mark ? LOCK_EX : LOCK_SH)) < 0)
        perror("lock device");
    else if (valid_geometry(fd, device != NULL)) {
        enum gpt_state state = read_gpt(fd, &gpt);
        if (status) {
            if (gpt.primary_valid) {
                puts(state == GPT_CONSISTENT ? "primary and backup GPT valid and consistent"
                                             : "primary GPT valid");
                print_slot(&gpt, 0);
                print_slot(&gpt, 1);
            }
            if (gpt.backup_array_crc_mismatch)
                printf("[backup_array_crc=MISMATCH, repairable_boot_attr_only=%s]\n",
                       state == GPT_STALE_BACKUP ? "yes" : "no");
            result = state == GPT_CONSISTENT ? 0 : 1;
        } else if (state == GPT_STALE_BACKUP && !repair_stale_backup) {
            fprintf(stderr, "stale backup GPT is repairable with --repair-stale-backup\n");
        } else if (state != GPT_INVALID) {
            result = mark_successful(fd, &gpt, slot, allow_inactive, state == GPT_STALE_BACKUP) ? 0 : 1;
        }
    }
    close(fd);
    return result;

invalid_usage:
    usage(stderr);
    return 2;
}
