#define _GNU_SOURCE
#include "../camera-wire.h"
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static unsigned char payload[MARBLE_MAX_FRAME + 1];

static void fail(const char *reason)
{
    fprintf(stderr, "fixture_mode_check=failed|reason=%s|errno=%d\n", reason, errno);
    exit(1);
}

static void read_exact(int fd, void *data, size_t bytes)
{
    unsigned char *p = data;
    while (bytes) {
        ssize_t n = read(fd, p, bytes);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) fail("read");
        p += n;
        bytes -= (size_t)n;
    }
}

static void expect(int fd, char expected)
{
    char actual;
    read_exact(fd, &actual, 1);
    if (actual != expected) fail("tag");
}

static void handoff(int control, int client)
{
    char tag = 'C';
    struct iovec body = {.iov_base = &tag, .iov_len = 1};
    union {
        struct cmsghdr align;
        char data[CMSG_SPACE(sizeof(int))];
    } ancillary = {0};
    struct msghdr msg = {.msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.data, .msg_controllen = sizeof(ancillary.data)};
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(int));
    *(int *)CMSG_DATA(cmsg) = client;
    if (sendmsg(control, &msg, MSG_NOSIGNAL) != 1) fail("handoff");
}

static const unsigned char yuv[4][3] = {{81, 90, 240}, {145, 54, 34},
    {41, 240, 110}, {210, 16, 146}};
static const unsigned char marker[] = {170, 166, 16};

static int64_t now_ms(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static int frame_client(int control, const char *request, size_t bytes)
{
    int clients[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, clients)) fail("client");
    int flags = fcntl(clients[1], F_GETFL);
    if (flags < 0 || fcntl(clients[1], F_SETFL, flags | O_NONBLOCK)) fail("nonblocking");
    handoff(control, clients[1]);
    close(clients[1]);
    if (write(clients[0], request, bytes) != (ssize_t)bytes) fail("write");
    return clients[0];
}

static unsigned char *map_ring(int client, unsigned mode, size_t size)
{
    char reply;
    struct iovec body = {.iov_base = &reply, .iov_len = 1};
    union {
        struct cmsghdr align;
        char bytes[CMSG_SPACE(sizeof(int))];
    } ancillary;
    struct msghdr msg = {.msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes)};
    if (recvmsg(client, &msg, MSG_CMSG_CLOEXEC) != 1 || reply != 'a' + mode ||
            (msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC))) fail("shm-mode");
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    if (!cmsg || cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS ||
        cmsg->cmsg_len != CMSG_LEN(sizeof(int))) fail("shm-fd");
    int fd;
    memcpy(&fd, CMSG_DATA(cmsg), sizeof(fd));
    struct stat st;
    const int expected = F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL;
    int seals = fcntl(fd, F_GET_SEALS);
    if (seals < 0 || (seals & expected) != expected || fstat(fd, &st) || st.st_size != (off_t)size)
        fail("shm-seals");
    if (ftruncate(fd, 0) != -1 || errno != EPERM ||
            mmap(NULL, size, PROT_WRITE, MAP_SHARED, fd, 0) != MAP_FAILED || errno != EPERM)
        fail("shm-writable");
    unsigned char *base = mmap(NULL, size, PROT_READ, MAP_SHARED, fd, 0);
    if (base == MAP_FAILED) fail("shm-map");
    close(fd);
    return base;
}

static unsigned receive_slot(int client)
{
    unsigned char frame[2];
    read_exact(client, frame, sizeof(frame));
    if (frame[0] != 'V' || frame[1] >= MARBLE_SHM_SLOTS) fail("shm-descriptor");
    return frame[1];
}

static void release_slots(int client, const char *acks, size_t count)
{
    if (write(client, acks, count) != (ssize_t)count) fail("shm-release");
}

static void reference_nv12(unsigned width, unsigned height)
{
    for (unsigned y = 0; y < height; ++y) {
        const unsigned q = y < height / 2 ? 0 : 2;
        memset(payload + (size_t)y * width, yuv[q][0], width / 2);
        memset(payload + (size_t)y * width + width / 2, yuv[q + 1][0], width / 2);
        if (y % 2) continue;
        unsigned char *chroma = payload + (size_t)width * height + (size_t)(y / 2) * width;
        for (unsigned x = 0; x < width; x += 2) {
            const unsigned corner = q + (x >= width / 2);
            chroma[x] = yuv[corner][1];
            chroma[x + 1] = yuv[corner][2];
        }
    }
    for (unsigned y = 0; y < height; y += 2) {
        if (y * 3000 < 1350 * height || y * 3000 >= 1455 * height) continue;
        for (unsigned x = 0; x < width; x += 2) {
            if (x * 4000 < 1810 * width || x * 4000 >= 1940 * width) continue;
            size_t luma = (size_t)y * width + x;
            size_t chroma = (size_t)width * height + (size_t)(y / 2) * width + x;
            memset(payload + luma, marker[0], 2);
            memset(payload + luma + width, marker[0], 2);
            memcpy(payload + chroma, marker + 1, 2);
        }
    }
}

static void check_shared(int control, int camera, bool fallback)
{
    unsigned mode = MARBLE_MODE_COUNT - 1;
    const char request[] = {'S', '0' + camera, 'a' + mode};
    if (fallback) mode = 0;
    const unsigned width = marble_modes[mode].width, height = marble_modes[mode].height;
    const size_t bytes = (size_t)width * height * 3 / 2;
    const size_t stride = marble_slot_stride(bytes, getpagesize()), total = MARBLE_SHM_SLOTS * stride;
    int client = frame_client(control, request, sizeof(request));
    unsigned char *base = map_ring(client, mode, total);
    reference_nv12(width, height);

    unsigned held = 0;
    char acks[MARBLE_SHM_SLOTS];
    for (unsigned i = 0; i < MARBLE_SHM_SLOTS; ++i) {
        unsigned slot = receive_slot(client);
        if (held & (1u << slot) || base[slot * stride] != 33 + i) fail("shm-order");
        held |= 1u << slot;
        acks[i] = '0' + slot;
    }
    /* Hold every slot while the HAL keeps producing. Its next frame number
     * must advance, and the client-owned slots must still be byte-exact. */
    usleep(300000);
    for (unsigned i = 0; i < MARBLE_SHM_SLOTS; ++i) {
        const unsigned char *frame = base + (acks[i] - '0') * stride;
        if (frame[0] != 33 + i || memcmp(frame + 1, payload + 1, bytes - 1)) fail("shm-overwrite");
    }
    release_slots(client, acks, sizeof(acks));

    unsigned frames = fallback ? 8 : 90;
    unsigned previous = 0;
    int64_t first = 0, last = 0;
    for (unsigned i = 0; i < frames; ++i) {
        unsigned slot = receive_slot(client);
        last = now_ms();
        const unsigned char *frame = base + slot * stride;
        unsigned number = frame[0] - 32u;
        if ((!i && (number < 10 || number >= 160)) || (i && number != (previous + 1) % 160) ||
                memcmp(frame + 1, payload + 1, bytes - 1)) fail("shm-frame-bytes");
        if (!i) first = last;
        previous = number;
        char ack = '0' + slot;
        release_slots(client, &ack, 1);
    }
    double fps = (frames - 1) * 1000.0 / (last - first);
    if (fps < 24.0 || fps > 34.0) fail("shm-fps");
    close(client);
    expect(control, 'D');
    if (memcmp(base + (acks[0] - '0') * stride + 1, payload + 1, bytes - 1)) fail("shm-after-close");
    munmap(base, total);
    printf("fixture_shm=passed|id=%d|size=%ux%u|frames=%u|ms=%lld|fps=%.1f|slots=4|seals=ok|corrupt=0\n",
        camera, width, height, frames, (long long)(last - first), fps);
}

static bool zoom_frame(int client, const unsigned char *shm, size_t stride,
    unsigned left, unsigned top, unsigned extent_x, unsigned extent_y, char *ack)
{
    const unsigned width = 640, height = 480;
    const unsigned char *frame = payload + 1;
    if (shm) {
        unsigned slot = receive_slot(client);
        frame = shm + slot * stride;
        *ack = '0' + slot;
    } else {
        read_exact(client, payload, width * height * 3 / 2 + 1);
        if (payload[0] != 'V') fail("zoom-frame-tag");
    }
    for (unsigned y = 64; y < height - 64; y += 16)
        for (unsigned x = 64; x < width - 64; x += 16) {
            unsigned sx = left + x * extent_x / width, sy = top + y * extent_y / height;
            /* Skip pixels at fixture chroma alignment boundaries. */
            if (abs((int)sx - 1810) < 14 || abs((int)sx - 1940) < 14 ||
                    abs((int)sy - 1350) < 14 || abs((int)sy - 1455) < 14) continue;
            const unsigned char *sample = sx >= 1810 && sx < 1940 && sy >= 1350 && sy < 1455
                ? marker : yuv[2 * (sy >= 1500) + (sx >= 2000)];
            const size_t uv = width * height + y / 2 * width + x;
            if (frame[y * width + x] != sample[0] || frame[uv] != sample[1] ||
                    frame[uv + 1] != sample[2]) return false;
        }
    return true;
}

static void check_zoom(int control, int camera, bool shared, bool extended)
{
    const char request[] = {shared ? (extended ? 's' : 'S') : (extended ? 'm' : 'M'),
        '0' + camera, 'a', MARBLE_ZOOM_COMMAND(200)};
    int client = frame_client(control, request, extended ? sizeof(request) : 3);
    const size_t stride = marble_slot_stride(640 * 480 * 3 / 2, getpagesize());
    const size_t total = MARBLE_SHM_SLOTS * stride;
    unsigned char *shm = shared ? map_ring(client, 0, total) : NULL;
    if (!shared) expect(client, 'a');
    if (extended) {
        uint8_t cap[4];
        read_exact(client, cap, sizeof(cap));
        if (marble_decode_zoom_limit(cap) != (camera ? 4.0f : 8.0f)) fail("zoom-limit");
    }
    unsigned left = extended ? 1000 : 0, top = extended ? 750 : 0;
    unsigned w = extended ? 2000 : 4000, h = extended ? 1500 : 3000;
    char ack;
    if (!zoom_frame(client, shm, stride, left, top, w, h, &ack)) fail("initial-zoom");
    const char partial[] = {'Z', 'F'};
    char held[sizeof(partial)];
    if (shared) release_slots(client, &ack, 1);
    for (unsigned i = 0; i < sizeof(partial); ++i) {
        /* Let the reader consume each fragment before sending the next. */
        release_slots(client, &partial[i], 1);
        usleep(40000);
        if (!zoom_frame(client, shm, stride, left, top, w, h, &held[i])) fail("partial-zoom");
    }
    /* Both payload bytes look like commands. Real LED commands and a slot
     * return follow them in the same stream write. */
    char tail[5] = {'3'};
    unsigned count = 1;
    if (shared) {
        memcpy(tail + count, held, sizeof(held));
        count += sizeof(held);
    }
    if (!camera) {
        tail[count++] = 'T';
        tail[count++] = 'O';
    }
    release_slots(client, tail, count);
    if (!camera) {
        expect(control, 'T');
        expect(control, 'O');
    }

    unsigned matches = 0, changed = camera ? 4 : 8;
    w = 4000 / changed;
    h = (3000 / changed + 1) & ~1u;
    for (unsigned i = 0; i < 12; ++i) {
        matches += zoom_frame(client, shm, stride, (4000 - w) / 2, (3000 - h) / 2, w, h, &ack);
        if (shared) release_slots(client, &ack, 1);
    }
    if (matches < 3) fail("max-zoom-clamp");
    const char reset[] = {MARBLE_ZOOM_COMMAND(0)};
    release_slots(client, reset, sizeof(reset));
    matches = 0;
    for (unsigned i = 0; i < 12; ++i) {
        matches += zoom_frame(client, shm, stride, 0, 0, 4000, 3000, &ack);
        if (shared) release_slots(client, &ack, 1);
    }
    if (matches < 3) fail("min-zoom-clamp");
    if (shared) {
        unsigned slots = 0;
        for (unsigned i = 0; i < MARBLE_SHM_SLOTS; ++i) slots |= 1u << receive_slot(client);
        if (slots != (1u << MARBLE_SHM_SLOTS) - 1) fail("zoom-slot-acks");
    }
    close(client);
    expect(control, 'D');
    if (shm) munmap(shm, total);
    printf("fixture_zoom_wire=passed|id=%d|transport=%s|handshake=%s|partial=yes|clamp=yes\n",
        camera, shared ? "shm" : "socket", extended ? "extended" : "legacy");
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    const int fallback = argv[1][0] == 'f';
    alarm(45);
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, fds)) fail("control");
    pid_t pid = fork();
    if (pid < 0) fail("fork");
    if (!pid) {
        close(fds[0]);
        if (dup2(fds[1], 3) != 3) _exit(2);
        close(fds[1]);
        if (fallback) setenv("FIXTURE_VGA_ONLY", "1", 1);
        setenv("ANDROID_I18N_ROOT", "/system", 1);
        setenv("MARBLE_CAMERA_DAEMON", "1", 1);
        setenv("LD_LIBRARY_PATH", "/vendor/lib64:/system/lib64/bootstrap", 1);
        execlp("chroot", "chroot", "/fixture-android", "/system/bin/bootstrap/linker64", "/probe", NULL);
        _exit(127);
    }
    close(fds[1]);
    expect(fds[0], 'R');
    for (unsigned mode = 0; mode < MARBLE_MODE_COUNT; ++mode) {
        for (int camera = 0; camera < 2; ++camera) {
            const char request[] = {'M', '0' + camera, 'a' + mode};
            int client = frame_client(fds[0], request, sizeof(request));
            unsigned actual = fallback ? 0 : mode;
            expect(client, 'a' + actual);
            struct marble_mode expected = marble_modes[actual];
            size_t luma = (size_t)expected.width * expected.height;
            size_t bytes = luma * 3 / 2;
            for (unsigned frame = 0; frame < 3; ++frame) {
                read_exact(client, payload, bytes + 1);
                if (payload[0] != 'V') fail("tag");
                for (unsigned corner = 0; corner < 4; ++corner) {
                    unsigned x = expected.width * (corner % 2 ? 3 : 1) / 4 & ~1u;
                    unsigned y = expected.height * (corner >= 2 ? 3 : 1) / 4 & ~1u;
                    size_t uv = 1 + luma + (y / 2) * expected.width + x;
                    if (payload[1 + y * expected.width + x] != yuv[corner][0] ||
                        payload[uv] != yuv[corner][1] || payload[uv + 1] != yuv[corner][2])
                        fail("nv12-quadrants");
                }
            }
            close(client);
            expect(fds[0], 'D');
            printf("fixture_mode_check=passed|cam=%d|requested=%ux%u|native=%ux%u|bytes=%zu\n",
                camera, marble_modes[mode].width, marble_modes[mode].height,
                expected.width, expected.height, bytes);
        }
    }
    for (int camera = 0; camera < 2; ++camera) {
        char id = '0' + camera;
        int client = frame_client(fds[0], &id, 1);
        read_exact(client, payload, 640 * 480 * 3 / 2);
        if (payload[0] != 33 || payload[1] != 81 || payload[640 * 480] != 90 ||
                payload[640 * 480 + 1] != 240) fail("v2-unframed");
        close(client);
        expect(fds[0], 'D');
        check_shared(fds[0], camera, fallback);
        if (!fallback)
            for (unsigned shared = 0; shared < 2; ++shared)
                for (unsigned extended = 0; extended < 2; ++extended)
                    check_zoom(fds[0], camera, shared, extended);
    }
    close(fds[0]);
    int status;
    return waitpid(pid, &status, 0) != pid || status != 0;
}
