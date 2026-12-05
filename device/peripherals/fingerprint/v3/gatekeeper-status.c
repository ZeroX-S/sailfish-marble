/* Observe signed integer returns on the pinned slot-B Gatekeeper path. The
 * kernel owns these anonymous return probes for the lifetime of their fds. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/perf_event.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define ROOT "/run/marble-fingerprint/root"
#define LIB ROOT "/vendor/lib64/"
#define GK LIB "hw/android.hardware.gatekeeper@1.0-impl-qti.so"
#define KM LIB "libkeymasterdeviceutils.so"
#define QSEE LIB "libQSEEComAPI.so"
static const struct probe {const char *file, *name; unsigned offset;} probes[] = {
    {GK, "enroll", 0x7c6c}, {GK, "verify", 0x7fb8}, {GK, "delete_user", 0x831c},
    {GK, "decode_enroll", 0x980c}, {KM, "spu_init", 0x5b08},
    {KM, "send_cbor", 0x583c}, {QSEE, "start_app", 0x7450}, {QSEE, "send_cmd", 0x7498}
};
struct ring {struct perf_event_mmap_page *page; const struct probe *probe;};
static void copy_ring(const struct perf_event_mmap_page *p, uint64_t index, void *out, size_t n)
{
    const char *data = (const char *)p + p->data_offset;
    size_t offset = index % p->data_size;
    size_t first = p->data_size - offset;
    if (first > n) first = n;
    memcpy(out, data + offset, first);
    memcpy((char *)out + first, data, n - first);
}

static void drain(const struct ring *ring)
{
    struct perf_event_mmap_page *p = ring->page;
    uint64_t pos = p->data_tail, end = __atomic_load_n(&p->data_head, __ATOMIC_ACQUIRE);
    while (end - pos >= sizeof(struct perf_event_header)) {
        struct perf_event_header h;
        copy_ring(p, pos, &h, sizeof(h));
        if (h.size < sizeof(h) || end - pos < h.size) break;
        if (h.type == PERF_RECORD_SAMPLE && h.size == sizeof(h) + 16) {
            uint64_t regs[2];
            copy_ring(p, pos + sizeof(h), regs, sizeof(regs));
            if (regs[0] == PERF_SAMPLE_REGS_ABI_64)
                fprintf(stderr, "qti function=%s rc=%d\n", ring->probe->name, (int32_t)regs[1]);
        } else if (h.type == PERF_RECORD_LOST) fputs("qti return samples lost\n", stderr);
        pos += h.size;
    }
    __atomic_store_n(&p->data_tail, pos, __ATOMIC_RELEASE);
}

static size_t attach(pid_t child, struct pollfd *fds, struct ring *rings, long cpus)
{
    unsigned type, bit;
    FILE *f = fopen("/sys/bus/event_source/devices/uprobe/type", "r");
    if (!f) return 0;
    int ok = fscanf(f, "%u", &type) == 1;
    fclose(f);
    if (!ok) return 0;
    f = fopen("/sys/bus/event_source/devices/uprobe/format/retprobe", "r");
    if (!f) return 0;
    ok = fscanf(f, "config:%u", &bit) == 1 && bit < 64;
    fclose(f);
    if (!ok) return 0;
    size_t n = 0;
    for (size_t i = 0; i < sizeof(probes)/sizeof(*probes); i++) {
        struct perf_event_attr attr = {
            .type = type, .size = sizeof(attr), .config = UINT64_C(1) << bit,
            .config1 = (uintptr_t)probes[i].file, .config2 = probes[i].offset,
            .sample_type = PERF_SAMPLE_REGS_USER, .sample_regs_user = 1, /* AArch64 x0 only */
            .sample_period = 1, .wakeup_events = 1, .inherit = 1
        };
        for (int cpu = 0; cpu < cpus; cpu++) {
            int fd = syscall(SYS_perf_event_open, &attr, child, cpu, -1, PERF_FLAG_FD_CLOEXEC);
            if (fd < 0) continue;
            void *p = mmap(NULL, 2 * sysconf(_SC_PAGESIZE), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
            if (p == MAP_FAILED) { close(fd); continue; }
            fds[n] = (struct pollfd){fd, POLLIN, 0};
            rings[n++] = (struct ring){p, probes + i};
        }
    }
    return n;
}

int main(void)
{
    int syncfd[2], status;
    if (pipe2(syncfd, O_CLOEXEC)) return 1;
    pid_t child = fork();
    if (child < 0) return 1;
    if (!child) {
        char ready;
        if (dup2(STDOUT_FILENO, STDERR_FILENO) < 0) _exit(1);
        close(syncfd[1]);
        if (read(syncfd[0], &ready, 1) != 1) _exit(1);
        close(syncfd[0]);
        execl("/usr/libexec/marble-fingerprint/fp-runtime", "fp-runtime", "enter", ROOT, "gatekeeper", NULL);
        _exit(127);
    }
    close(syncfd[0]);
    long cpus = sysconf(_SC_NPROCESSORS_CONF);
    size_t cap = cpus > 0 && cpus <= 256 ? cpus * (sizeof(probes)/sizeof(*probes)) : 0;
    struct pollfd *fds = calloc(cap, sizeof(*fds));
    struct ring *rings = calloc(cap, sizeof(*rings));
    size_t n = cap && fds && rings ? attach(child, fds, rings, cpus) : 0;
    fprintf(stderr, "qti return probe rings=%zu\n", n);
    if (write(syncfd[1], "1", 1) != 1) return 1;
    close(syncfd[1]);
    for (;;) {
        pid_t rc = waitpid(child, &status, n ? WNOHANG : 0);
        if (rc < 0 && errno == EINTR) continue;
        if (rc < 0) return 1;
        for (size_t i = 0; i < n; i++) drain(rings + i);
        if (rc == child) break;
        poll(fds, n, 250);
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}
