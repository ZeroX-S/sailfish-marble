// Native 64-bit Linux ABI for the SM8450 downstream qcom-hv-haptics driver.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

struct fifo_stream {
    uint32_t id, length, rate_hz;
    const int8_t *samples;
};
_Static_assert(sizeof(struct fifo_stream) == 24 &&
               offsetof(struct fifo_stream, samples) == 16, "requires native LP64");
_Static_assert(sizeof(struct ff_effect) == 48, "unexpected evdev ABI");

static void pause_ms(unsigned ms)
{
    struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000};
    while (nanosleep(&t, &t) < 0 && errno == EINTR) {}
}

static double uptime_s(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void show_file(const char *path)
{
    char buf[256];
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t n = fd < 0 ? -1 : read(fd, buf, sizeof(buf) - 1);
    if (n < 0) {
        fprintf(stderr, "%s: %s\n", path, strerror(errno));
    } else {
        buf[n] = 0;
        buf[strcspn(buf, "\r\n")] = 0;
        printf("%s=%s\n", path, buf);
    }
    if (fd >= 0) close(fd);
}

static void irq_snapshot(void)
{
    char line[1024];
    FILE *f = fopen("/proc/interrupts", "r");
    if (!f) { perror("/proc/interrupts"); return; }
    while (fgets(line, sizeof(line), f)) {
        if (strstr(line, "fifo-empty")) {
            printf("irq %s", line);
            fclose(f);
            return;
        }
    }
    puts("fifo-empty IRQ count unavailable");
    fclose(f);
}

// This PMIC uses a dense 16-bit-address, 8-bit-value regmap. Verify its
// range before using nine-byte "aaaa: vv\n" offsets. Never scan other PMICs.
#define PMIC_MAP "/sys/kernel/debug/regmap/0-03/"
static int open_registers(void)
{
    char range[32] = {0};
    int fd = open(PMIC_MAP "range", O_RDONLY | O_CLOEXEC);
    if (fd < 0) { perror(PMIC_MAP "range"); return -1; }
    ssize_t n = read(fd, range, sizeof(range) - 1);
    close(fd);
    if (n != 7 || strcmp(range, "0-ffff\n")) {
        fprintf(stderr, "PMIC register layout unavailable or different\n");
        return -1;
    }
    fd = open(PMIC_MAP "registers", O_RDONLY | O_CLOEXEC);
    if (fd < 0) perror(PMIC_MAP "registers");
    return fd;
}

static void registers(int fd, const char *phase)
{
    static const unsigned reg[] = {
        0xf046, 0xf04c, 0xf00c, 0xf246, 0xf241, 0xf20b, 0xf048, 0xf126,
        0xf049, 0xf063, 0xf068, 0xf04e, 0xf05c, 0xf05d, 0xf124
    };
    if (fd < 0) return;
    printf("t=%.4f %s", uptime_s(), phase);
    for (size_t i = 0; i < sizeof(reg)/sizeof(reg[0]); i++) {
        char line[10] = {0};
        unsigned addr, val;
        ssize_t n = pread(fd, line, 9, (off_t)reg[i] * 9);
        if (n == 9 && sscanf(line, "%4x: %2x", &addr, &val) == 2 && addr == reg[i])
            printf(" %04x=%02x", addr, val);
        else
            printf(" %04x=?", reg[i]);
    }
    putchar('\n');
}

static void kernel_messages(int fd)
{
    if (fd < 0) return;
    char buf[8192];
    for (int i = 0; i < 4096; i++) {
        ssize_t n = read(fd, buf, sizeof(buf) - 1);
        if (n < 0 && errno == EPIPE) { puts("kmsg overrun"); continue; }
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno != EAGAIN) perror("read kmsg");
        if (n <= 0) return;
        buf[n] = 0;
        if (strcasestr(buf, "hapt") || strcasestr(buf, "sdam") ||
            strcasestr(buf, "boost") || strcasestr(buf, "spmi") || strcasestr(buf, "pbs"))
            printf("kmsg %s", buf);
    }
    puts("kmsg drain limit reached");
}

static int event(int fd, int id, int value)
{
    struct input_event ev = {.type = EV_FF, .code = id, .value = value};
    ssize_t n;
    do { n = write(fd, &ev, sizeof(ev)); } while (n < 0 && errno == EINTR);
    if (n == sizeof(ev)) return 0;
    if (n >= 0) errno = EIO;
    perror(value ? "play write" : "stop write");
    return -1;
}

static int trial(int fd, int regs, int kmsg, const char *label,
                 struct ff_effect *effect, unsigned duration, int16_t *id_data)
{
    int failed = 0;
    // Allow the two-second delayed HBOOST release between comparisons.
    pause_ms(2200);
    printf("\nt=%.4f trial=%s\n", uptime_s(), label);
    registers(regs, "before_upload");
    irq_snapshot();
    effect->id = -1;
    if (ioctl(fd, EVIOCSFF, effect) < 0) {
        perror("EVIOCSFF");
        kernel_messages(kmsg);
        return 1;
    }
    if (id_data) {
        printf("dt_id=%d returned_sec=%d returned_ms=%d\n",
               id_data[0], id_data[1], id_data[2]);
        // Allow the last sample/brake to finish even with truncated durations.
        long ms = (long)id_data[1] * 1000 + id_data[2];
        if (ms > 0 && ms <= 500) duration = (unsigned)ms;
    }
    registers(regs, "after_upload");
    printf("t=%.4f play=%s slot=%d\n", uptime_s(), label, effect->id);
    if (event(fd, effect->id, 1) < 0) {
        failed = 1;
    } else {
        pause_ms(4);
        registers(regs, "after_start");
        pause_ms(duration + 20);
        registers(regs, "before_stop");
    }
    failed |= event(fd, effect->id, 0) < 0;
    if (ioctl(fd, EVIOCRMFF, (int)effect->id) < 0) {
        perror("EVIOCRMFF");
        failed = 1;
    }
    irq_snapshot();
    kernel_messages(kmsg);
    return failed;
}

static int stream_trial(int fd, int regs, int kmsg, const char *name,
                        const int8_t *samples, unsigned length, int magnitude)
{
    struct fifo_stream stream = {.length = length, .rate_hz = 24000, .samples = samples};
    struct ff_effect effect = {.type = FF_PERIODIC, .u.periodic = {
        .waveform = FF_CUSTOM, .magnitude = magnitude,
        .custom_len = sizeof(stream), .custom_data = (int16_t *)(void *)&stream}};
    return trial(fd, regs, kmsg, name, &effect, length * 1000 / stream.rate_hz + 1, NULL);
}

int main(int argc, char **argv)
{
    if (argc != 2 && argc != 3) {
        fprintf(stderr, "usage: %s /dev/input/eventN [marble effect_0.bin]\n", argv[0]);
        return 2;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    int8_t click[381];
    if (argc == 3) {
        FILE *f = fopen(argv[2], "rb");
        if (!f) { perror(argv[2]); return 2; }
        int valid = fread(click, 1, sizeof(click), f) == sizeof(click) &&
                    fgetc(f) == EOF && !ferror(f);
        fclose(f);
        if (!valid) { fputs("Expected the 381-byte marble click\n", stderr); return 2; }
    }

    int fd = open(argv[1], O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) { perror(argv[1]); return 1; }
    char name[128] = {0};
    uint8_t bits[(FF_CNT + 7) / 8] = {0};
    if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0 ||
        strcmp(name, "qcom-hv-haptics") ||
        ioctl(fd, EVIOCGBIT(EV_FF, sizeof(bits)), bits) < 0) {
        fprintf(stderr, "Expected qcom-hv-haptics with readable capabilities, got '%s'\n", name);
        return 1;
    }
    const int needed[] = {FF_CONSTANT, FF_PERIODIC, FF_CUSTOM};
    for (size_t i = 0; i < sizeof(needed)/sizeof(needed[0]); i++) {
        if (!(bits[needed[i] / 8] & (1u << (needed[i] % 8)))) {
            fprintf(stderr, "Missing FF capability %#x\n", needed[i]);
            return 1;
        }
    }
    int regs = open_registers();
    int kmsg = open("/dev/kmsg", O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (kmsg < 0) perror("/dev/kmsg");
    else if (lseek(kmsg, 0, SEEK_END) < 0) {
        perror("seek to new kernel records"); close(kmsg); kmsg = -1;
    }
    show_file("/proc/sys/kernel/random/boot_id");
    show_file("/proc/sys/kernel/osrelease");
    show_file("/sys/class/qcom-haptics/lra_frequency_hz");
    show_file("/sys/class/qcom-haptics/lra_impedance");
    show_file("/sys/kernel/debug/haptics/preload_effect_idx");
    show_file("/sys/kernel/debug/haptics/effect0/vmax_mv");

    struct ff_effect direct = {.type = FF_CONSTANT, .replay.length = 200,
                               .u.constant.level = 24576};
    int failed = trial(fd, regs, kmsg, "constant-baseline", &direct, 200, NULL);
    for (int id = 0; id <= 5; id++) {
        char label[24];
        snprintf(label, sizeof(label), "DT-effect-%d", id);
        int16_t data[3] = {id, 0, 0};
        struct ff_effect e = {.type = FF_PERIODIC, .u.periodic = {
            .waveform = FF_CUSTOM, .magnitude = 0x7fff,
            .custom_len = sizeof(data), .custom_data = data}};
        failed |= trial(fd, regs, kmsg, label, &e, 55, data);
    }
    if (argc == 3)
        failed |= stream_trial(fd, regs, kmsg, "Lineage-click", click, sizeof(click), 0x7fff);

    int8_t sine[4800]; // 200 ms at the HAL sample rate, with 5 ms ramps.
    for (unsigned i = 0; i < sizeof(sine); i++) {
        unsigned edge = i < sizeof(sine)/2 ? i : sizeof(sine) - 1 - i;
        double envelope = edge < 120 ? edge / 120.0 : 1.0;
        sine[i] = (int8_t)lround(96 * envelope * sin(2 * M_PI * 172 * i / 24000.0));
    }
    failed |= stream_trial(fd, regs, kmsg, "FIFO-172Hz", sine, sizeof(sine), 0x3fff);
    failed |= trial(fd, regs, kmsg, "constant-after-FIFO", &direct, 200, NULL);
    pause_ms(2200);
    registers(regs, "after_boost_off_delay");
    kernel_messages(kmsg);
    if (regs >= 0) close(regs);
    if (kmsg >= 0) close(kmsg);
    close(fd);
    printf("evdev_sequence=%s physical_result=requires_observation\n", failed ? "error" : "accepted");
    return !!failed;
}
