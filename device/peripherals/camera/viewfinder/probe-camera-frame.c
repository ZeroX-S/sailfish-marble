#define _GNU_SOURCE
#include <android/hardware_buffer.h>
#include <dlfcn.h>
#include <errno.h>
#include <hardware/camera3.h>
#include <link.h>
#include <fcntl.h>
#include <string.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/ucontext.h>
#include <time.h>
#include <unistd.h>
#include "camera-wire.h"
#ifdef __aarch64__
#include <arm_neon.h>
#endif
#ifndef F_SEAL_FUTURE_WRITE
#define F_SEAL_FUTURE_WRITE 0x0010
#endif

/* This source uses Linux GCC's headers and links to Bionic. */
extern int *__errno(void);
#undef errno
#define errno (*__errno())

enum { FRAME = 1, MAX_BUFFERS = 16, CONTROL = 3, PIPELINE_DEPTH = 4, INFLIGHT_MAX = 8 };
enum transport { LEGACY, SOCKET_FRAMES, SHM_FRAMES };
static camera_module_t *module;
static int (*lock_planes)(AHardwareBuffer *, uint64_t, int32_t, const ARect *, AHardwareBuffer_Planes *);
static int (*unlock)(AHardwareBuffer *, int32_t *);
static int (*find_entry)(const camera_metadata_t *, uint32_t, camera_metadata_ro_entry_t *);
static size_t (*entry_count)(const camera_metadata_t *);
static struct {
    camera_metadata_t *(*clone)(const camera_metadata_t *);
    int (*find)(camera_metadata_t *, uint32_t, camera_metadata_entry_t *);
    int (*update)(camera_metadata_t *, size_t, const void *, size_t, camera_metadata_entry_t *);
    int (*add)(camera_metadata_t *, uint32_t, const void *, size_t);
    void (*free)(camera_metadata_t *);
    camera_metadata_t *(*allocate)(size_t, size_t);
    int (*append)(camera_metadata_t *, const camera_metadata_t *);
    size_t (*data_count)(const camera_metadata_t *);
} metadata;

/* Bionic's default mutex and condition variable use zero initializers. */
static pthread_mutex_t camera_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t camera_event = PTHREAD_COND_INITIALIZER;
static struct in_flight_frame {
    uint32_t number;
    unsigned partial;
    int index, fence;
    bool buffer_ready, shutter, capture_flash;
} in_flight_ring[INFLIGHT_MAX];
static unsigned allocated_count, partial_count;
static uint32_t last_submitted, last_shutter, last_final_result, flash_frame;
static uint64_t shutter_time;
static unsigned free_slots, requested_zoom_x100;
static bool managed, streaming, stopped, failed, closing, fire_next;

static unsigned char nv12[MARBLE_MAX_FRAME];
static unsigned width, height;
static size_t frame_bytes;
static camera3_stream_t *output_stream;
static AHardwareBuffer_Desc description;
static int (*allocate_buffer)(const AHardwareBuffer_Desc *, AHardwareBuffer **);
static void (*release_buffer)(AHardwareBuffer *);
static const native_handle_t *(*native_handle)(const AHardwareBuffer *);
static struct frame_buffer {
    AHardwareBuffer *object;
    buffer_handle_t handle;
    bool held;
} pool[MAX_BUFFERS];

static void print_hex(uintptr_t value)
{
    char text[17];
    static const char digits[] = "0123456789abcdef";
    for (unsigned i = 0; i < 16; ++i) {
        text[15 - i] = digits[value & 15];
        value >>= 4;
    }
    text[16] = '\n';
    write(2, text, sizeof(text));
}

static void crash_handler(int signal, siginfo_t *info, void *ucontext)
{
    (void)info;
    const ucontext_t *ctx = ucontext;
    const mcontext_t *regs = &ctx->uc_mcontext;
    static const char header[] = "marble_camera_frame_crash=pc,sp,x0..x30\n";
    write(2, header, sizeof(header) - 1);
    print_hex(regs->pc);
    print_hex(regs->sp);
    for (unsigned i = 0; i < 31; ++i) print_hex(regs->regs[i]);
    _exit(128 + signal);
}

static int library_address(struct dl_phdr_info *info, size_t size, void *data)
{
    (void)size;
    (void)data;
    dprintf(2, "marble_camera_frame_library=%016lx|%s\n", info->dlpi_addr, info->dlpi_name);
    return 0;
}

static void camera_status(const camera_module_callbacks_t *callbacks, int id, int status)
{
    (void)callbacks;
    dprintf(1, "marble_camera_module_event=device|id=%d|status=%d\n", id, status);
}

static void torch_status(const camera_module_callbacks_t *callbacks, const char *id, int status)
{
    (void)callbacks;
    dprintf(1, "marble_camera_module_event=torch|id=%s|status=%d\n", id, status);
}

/* Called with camera_lock held. */
static int buffer_index(const camera3_stream_buffer_t *buf)
{
    if (!buf || buf->stream != output_stream || !buf->buffer) return -1;
    for (unsigned i = 0; i < allocated_count; ++i)
        if (pool[i].held && *buf->buffer == pool[i].handle) return (int)i;
    return -1;
}

static camera3_buffer_request_status_t request_buffers(const camera3_callback_ops_t *callbacks,
    uint32_t count, const camera3_buffer_request_t *requests, uint32_t *returned,
    camera3_stream_buffer_ret_t *results)
{
    (void)callbacks;
    if (!returned) return CAMERA3_BUF_REQ_FAILED_ILLEGAL_ARGUMENTS;
    *returned = 0;
    pthread_mutex_lock(&camera_lock);
    if (!managed || count != 1 || !requests || !results || requests[0].stream != output_stream ||
        !results[0].output_buffers || !requests[0].num_buffers_requested) {
        pthread_mutex_unlock(&camera_lock);
        return CAMERA3_BUF_REQ_FAILED_ILLEGAL_ARGUMENTS;
    }
    unsigned requested = requests[0].num_buffers_requested;
    if (!streaming || last_submitted == FRAME)
        dprintf(1, "marble_camera_frame_hal_buffers=request|count=%u\n", requested);
    unsigned got = 0;
    unsigned slots[MAX_BUFFERS];
    results[0].stream = output_stream;
    *returned = 1;
    for (unsigned i = 0; !closing && i < allocated_count && got < requested; ++i) {
        if (pool[i].held) continue;
        pool[i].held = true;
        slots[got] = i;
        results[0].output_buffers[got++] = (camera3_stream_buffer_t){
            .stream = output_stream, .buffer = &pool[i].handle, .status = CAMERA3_BUFFER_STATUS_OK,
            .acquire_fence = -1, .release_fence = -1,
        };
    }
    if (got != requested)
        for (unsigned i = 0; i < got; ++i) pool[slots[i]].held = false;
    results[0].status = got == requested ? CAMERA3_PS_BUF_REQ_OK : CAMERA3_PS_BUF_REQ_MAX_BUFFER_EXCEEDED;
    results[0].num_output_buffers = got == requested ? got : 0;
    pthread_mutex_unlock(&camera_lock);
    return got == requested ? CAMERA3_BUF_REQ_OK : CAMERA3_BUF_REQ_FAILED_PARTIAL;
}

static bool wait_fence(int fd, int client)
{
    if (fd < 0) return fd == -1;
    struct pollfd fds[] = {
        {.fd = fd, .events = POLLIN},
        {.fd = client, .events = POLLRDHUP},
        {.fd = client >= 0 ? CONTROL : -1, .events = POLLHUP},
    };
    int rc;
    do rc = poll(fds, 3, 2000); while (rc < 0 && errno == EINTR);
    close(fd);
    return rc > 0 && (fds[0].revents & POLLIN) && !(fds[0].revents & (POLLERR | POLLNVAL));
}

static void return_buffers(const camera3_callback_ops_t *callbacks, uint32_t count,
    const camera3_stream_buffer_t *const *buffers)
{
    (void)callbacks;
    dprintf(1, "marble_camera_frame_hal_buffers=return-unused|count=%u\n", count);
    for (uint32_t i = 0; i < count; ++i) {
        bool ready = buffers[i] && wait_fence(buffers[i]->release_fence, -1);
        pthread_mutex_lock(&camera_lock);
        int slot = buffer_index(buffers[i]);
        if (!ready || slot < 0) failed = true;
        else pool[slot].held = false;
        pthread_cond_signal(&camera_event);
        pthread_mutex_unlock(&camera_lock);
    }
}

static void on_result(const camera3_callback_ops_t *callbacks, const camera3_capture_result_t *result)
{
    (void)callbacks;
    if (!result) return;
    pthread_mutex_lock(&camera_lock);
    struct in_flight_frame *frame = &in_flight_ring[result->frame_number % INFLIGHT_MAX];
    bool current = frame->number == result->frame_number;
    /* Final partial metadata can arrive after this buffer has been recycled. */
    if (current && result->result && result->partial_result > frame->partial)
        frame->partial = result->partial_result;
    if (result->result && result->partial_result == partial_count &&
            result->frame_number > last_final_result)
        last_final_result = result->frame_number;
    if (result->num_output_buffers) {
        if (!current || result->num_output_buffers != 1 || !result->output_buffers || frame->buffer_ready) {
            if (result->output_buffers)
                for (unsigned i = 0; i < result->num_output_buffers; ++i) {
                    int fd = result->output_buffers[i].release_fence;
                    if (fd >= 0) close(fd);
                }
            failed = true;
        } else {
            const camera3_stream_buffer_t *buffer = &result->output_buffers[0];
            frame->index = buffer_index(buffer);
            frame->fence = buffer->release_fence;
            frame->buffer_ready = true;
            if (!closing && (buffer->status != CAMERA3_BUFFER_STATUS_OK || frame->index < 0)) failed = true;
            if (!streaming || frame->number == FRAME || failed)
                dprintf(1, "marble_camera_frame_hal_buffers=result|status=%d|index=%d\n",
                    buffer->status, frame->index);
        }
    }
    pthread_cond_signal(&camera_event);
    pthread_mutex_unlock(&camera_lock);
}

static void on_notify(const camera3_callback_ops_t *callbacks, const camera3_notify_msg_t *msg)
{
    (void)callbacks;
    if (!msg) return;
    pthread_mutex_lock(&camera_lock);
    if (msg->type == CAMERA3_MSG_ERROR && !closing) {
        dprintf(2, "marble_camera_notify=error|code=%d|frame=%u\n",
            msg->message.error.error_code, msg->message.error.frame_number);
        failed = true;
    } else if (msg->type == CAMERA3_MSG_SHUTTER && !closing) {
        uint32_t number = msg->message.shutter.frame_number;
        uint64_t timestamp = msg->message.shutter.timestamp;
        if (number <= last_shutter || number > last_submitted || timestamp <= shutter_time) {
            dprintf(2, "marble_camera_notify=invalid-shutter|frame=%u|previous=%u\n", number, last_shutter);
            failed = true;
        }
        last_shutter = number;
        shutter_time = timestamp;
        struct in_flight_frame *frame = &in_flight_ring[number % INFLIGHT_MAX];
        if (frame->number == number) frame->shutter = true;
    }
    pthread_cond_signal(&camera_event);
    pthread_mutex_unlock(&camera_lock);
}

static bool valid_planes(const AHardwareBuffer_Planes *planes)
{
    if (planes->planeCount != 3) return false;
    for (unsigned i = 0; i < 3; ++i) {
        const AHardwareBuffer_Plane *p = &planes->planes[i];
        unsigned columns = i ? width / 2 : width;
        if (!p->data || !p->pixelStride ||
            p->rowStride <= (uint64_t)(columns - 1) * p->pixelStride) return false;
    }
    return true;
}

enum uv_order { PLANAR, NV12, NV21 };

static enum uv_order chroma_order(const AHardwareBuffer_Planes *planes)
{
    const AHardwareBuffer_Plane *cb = &planes->planes[1], *cr = &planes->planes[2];
    if (cb->pixelStride == 2 && cr->pixelStride == 2 && cb->rowStride == cr->rowStride &&
            cb->rowStride >= width) {
        if ((uintptr_t)cr->data == (uintptr_t)cb->data + 1) return NV12;
        if ((uintptr_t)cb->data == (uintptr_t)cr->data + 1) return NV21;
    }
    return PLANAR;
}

static void pack_nv12(const AHardwareBuffer_Planes *planes, unsigned char *dst)
{
    const AHardwareBuffer_Plane *luma = &planes->planes[0];
    const AHardwareBuffer_Plane *cb = &planes->planes[1], *cr = &planes->planes[2];
    const size_t y_size = (size_t)width * height;
    if (luma->pixelStride == 1 && luma->rowStride == width) {
        memcpy(dst, luma->data, y_size);
    } else {
        for (unsigned y = 0; y < height; ++y) {
            const unsigned char *src = (const unsigned char *)luma->data + (size_t)y * luma->rowStride;
            unsigned char *row = dst + (size_t)y * width;
            if (luma->pixelStride == 1) memcpy(row, src, width);
            else for (unsigned x = 0; x < width; ++x) row[x] = src[(size_t)x * luma->pixelStride];
        }
    }

    dst += y_size;
    enum uv_order order = chroma_order(planes);
    if (order == NV12 && cb->rowStride == width) {
        memcpy(dst, cb->data, y_size / 2);
        return;
    }
    for (unsigned y = 0; y < height / 2; ++y, dst += width) {
        const unsigned char *u = (const unsigned char *)cb->data + (size_t)y * cb->rowStride;
        const unsigned char *v = (const unsigned char *)cr->data + (size_t)y * cr->rowStride;
        if (order == NV12) {
            memcpy(dst, u, width);
        } else if (order == NV21) {
            unsigned x = 0;
#ifdef __aarch64__
            for (; x + 32 <= width; x += 32) {
                uint8x16x2_t vu = vld2q_u8(v + x);
                uint8x16x2_t uv = {{vu.val[1], vu.val[0]}};
                vst2q_u8(dst + x, uv);
            }
#endif
            for (; x < width; x += 2) {
                dst[x] = v[x + 1];
                dst[x + 1] = v[x];
            }
        } else {
            for (unsigned x = 0; x < width / 2; ++x) {
                dst[2*x] = u[(size_t)x * cb->pixelStride];
                dst[2*x+1] = v[(size_t)x * cr->pixelStride];
            }
        }
    }
}

static int64_t now_us(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000 + ts.tv_nsec / 1000;
}

static int64_t now_ms(void)
{
    return now_us() / 1000;
}

struct client_commands {
    int fd, wake;
    enum transport transport;
    bool rear;
    unsigned max_zoom_x100;
};

static unsigned clamp_zoom(unsigned zoom, unsigned maximum)
{
    return zoom < MARBLE_ZOOM_1X ? MARBLE_ZOOM_1X : zoom > maximum ? maximum : zoom;
}

static bool peer_lost(int client)
{
    if (client < 0) return false;
    struct pollfd fds[] = {{.fd = client, .events = POLLRDHUP}, {.fd = CONTROL}};
    return poll(fds, 2, 0) > 0 && (fds[0].revents || fds[1].revents);
}

/* Dispatch owns the LED and its timer. This reader also returns shm slots
 * while the capture thread is waiting for Camera3 or packing a frame. */
static void *read_client(void *data)
{
    const struct client_commands *client = data;
    int64_t flash_ack_deadline = 0;
    unsigned zoom_bytes = 0, zoom = 0;
    struct pollfd fds[] = {
        {.fd = client->fd, .events = POLLIN | POLLRDHUP},
        {.fd = CONTROL, .events = POLLIN},
        {.fd = client->wake, .events = POLLIN},
    };
    for (;;) {
        int64_t remaining = flash_ack_deadline ? flash_ack_deadline - now_ms() : -1;
        if (flash_ack_deadline && remaining <= 0) break;
        int rc = poll(fds, 3, (int)remaining);
        if (rc < 0 && errno == EINTR) continue;
        if (rc <= 0 || fds[2].revents || (fds[0].revents & ~POLLIN) || (fds[1].revents & ~POLLIN))
            break;
        if (fds[1].revents & POLLIN) {
            char reply;
            if (!flash_ack_deadline || recv(CONTROL, &reply, 1, MSG_DONTWAIT) != 1 || reply != 'A') break;
            flash_ack_deadline = 0;
            pthread_mutex_lock(&camera_lock);
            fire_next = true;
            pthread_mutex_unlock(&camera_lock);
        }
        if (!(fds[0].revents & POLLIN)) continue;
        for (;;) {
            unsigned char bytes[64];
            ssize_t n = recv(client->fd, bytes, sizeof(bytes), MSG_DONTWAIT);
            if (n < 0 && errno == EINTR) continue;
            if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) break;
            if (n <= 0) goto lost;
            unsigned released = 0;
            for (ssize_t i = 0; i < n; ++i) {
                unsigned char command = bytes[i];
                if (zoom_bytes) {
                    zoom = (zoom << 8) | command;
                    if (!--zoom_bytes) {
                        pthread_mutex_lock(&camera_lock);
                        requested_zoom_x100 = clamp_zoom(zoom, client->max_zoom_x100);
                        pthread_mutex_unlock(&camera_lock);
                    }
                    continue;
                }
                if (command == 'Z' && client->transport != LEGACY) {
                    zoom = 0;
                    zoom_bytes = 2;
                    continue;
                }
                if (client->transport == SHM_FRAMES && command >= '0' && command < '0' + MARBLE_SHM_SLOTS) {
                    released |= 1u << (command - '0');
                    continue;
                }
                if (client->transport == LEGACY || !client->rear ||
                        (command != 'O' && command != 'T' && command != 'F')) goto lost;
                if (command == 'F' && flash_ack_deadline) continue;
                if (send(CONTROL, &command, 1, MSG_NOSIGNAL | MSG_DONTWAIT) != 1) goto lost;
                if (command == 'F') flash_ack_deadline = now_ms() + 250;
            }
            if (released) {
                pthread_mutex_lock(&camera_lock);
                free_slots |= released;
                pthread_mutex_unlock(&camera_lock);
            }
            /* Stay interruptible even if a client continuously writes. */
            struct pollfd wake = {.fd = client->wake, .events = POLLIN};
            if (poll(&wake, 1, 0) > 0) goto lost;
        }
    }
lost:
    shutdown(client->fd, SHUT_RDWR);
    pthread_mutex_lock(&camera_lock);
    stopped = true;
    pthread_cond_signal(&camera_event);
    pthread_mutex_unlock(&camera_lock);
    return NULL;
}

static bool send_socket_frame(int client, bool tagged, bool capture_flash)
{
    int64_t deadline = now_ms() + 6000;
    size_t sent = 0;
    while (sent < frame_bytes + tagged) {
        struct pollfd fds[] = {
            {.fd = client, .events = POLLRDHUP | POLLOUT},
            {.fd = CONTROL, .events = POLLHUP},
        };
        int64_t left = deadline - now_ms();
        if (left <= 0) return false;
        int rc = poll(fds, 2, (int)left);
        if (rc < 0 && errno == EINTR) continue;
        if (rc <= 0 || fds[1].revents || fds[0].revents != POLLOUT) return false;
        const char tag = capture_flash ? 'F' : 'V';
        size_t offset = sent - (sent && tagged);
        const void *data = tagged && !sent ? (const void *)&tag : nv12 + offset;
        size_t size = tagged && !sent ? 1 : frame_bytes - offset;
        ssize_t n = send(client, data, size, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && (errno == EINTR || errno == EAGAIN)) continue;
        if (n <= 0) return false;
        sent += (size_t)n;
    }
    return true;
}

static bool send_mode(int client, unsigned mode, int shm_fd)
{
    char reply = 'a' + mode;
    if (shm_fd < 0) return send(client, &reply, 1, MSG_NOSIGNAL | MSG_DONTWAIT) == 1;
    struct iovec body = {.iov_base = &reply, .iov_len = 1};
    union {
        struct cmsghdr align;
        char bytes[CMSG_SPACE(sizeof(int))];
    } ancillary = {0};
    struct msghdr msg = {
        .msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(shm_fd));
    memcpy(CMSG_DATA(cmsg), &shm_fd, sizeof(shm_fd));
    return sendmsg(client, &msg, MSG_NOSIGNAL | MSG_DONTWAIT) == 1;
}

static bool send_zoom_limit(int client, float limit)
{
    uint8_t bytes[4];
    marble_encode_zoom_limit(bytes, limit);
    size_t sent = 0;
    while (sent < sizeof(bytes)) {
        ssize_t n = send(client, bytes + sent, sizeof(bytes) - sent, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return false;
        sent += (size_t)n;
    }
    return true;
}

static bool write_all(int fd, const void *data, size_t size)
{
    const unsigned char *p = data;
    while (size) {
        ssize_t n = write(fd, p, size);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return false;
        p += n;
        size -= (size_t)n;
    }
    return true;
}

static unsigned char clamp(int value)
{
    return value < 0 ? 0 : value > 255 ? 255 : (unsigned char)value;
}

static bool save_still(void)
{
    /* Files are new in the probe's private chroot. The parent publishes them after close. */
    int fd = open("/frame.nv12", O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) return false;
    bool ok = write_all(fd, nv12, frame_bytes);
    if (close(fd) || !ok) return false;
    fd = open("/frame.ppm", O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0) return false;
    static const char header[] = "P6\n640 480\n255\n";
    ok = write_all(fd, header, sizeof(header) - 1);
    for (unsigned y = 0; ok && y < height; ++y) {
        unsigned char line[1920 * 3];
        for (unsigned x = 0; x < width; ++x) {
            int c = nv12[y * width + x] - 16;
            unsigned uv = width * height + y / 2 * width + (x & ~1u);
            int u = nv12[uv] - 128, v = nv12[uv + 1] - 128;
            line[3*x] = clamp((298*c + 409*v + 128) >> 8);
            line[3*x+1] = clamp((298*c - 100*u - 208*v + 128) >> 8);
            line[3*x+2] = clamp((298*c + 516*u + 128) >> 8);
        }
        ok = write_all(fd, line, (size_t)width * 3);
    }
    return close(fd) == 0 && ok;
}

static bool load_module(void)
{
    const char *stage = "load";
    int result = -1;
    void *vendor = dlopen("/vendor/lib64/hw/camera.xiaomi.so", RTLD_NOW | RTLD_LOCAL);
    void *window = dlopen("libnativewindow.so", RTLD_NOW | RTLD_LOCAL);
    if (!vendor || !window) goto failed_load;
    module = dlsym(vendor, "HMI");
    allocate_buffer = dlsym(window, "AHardwareBuffer_allocate");
    lock_planes = dlsym(window, "AHardwareBuffer_lockPlanes");
    unlock = dlsym(window, "AHardwareBuffer_unlock");
    native_handle = dlsym(window, "AHardwareBuffer_getNativeHandle");
    release_buffer = dlsym(window, "AHardwareBuffer_release");
    stage = "resolve";
    if (!module || !allocate_buffer || !lock_planes || !unlock || !native_handle || !release_buffer)
        goto failed_load;
    stage = "module-init";
    if (module->init && (result = module->init()) != 0) goto failed_load;
    int cameras = module->get_number_of_cameras();
    if (cameras < 2) goto failed_load;
    static const camera_module_callbacks_t module_callbacks = {
        .camera_device_status_change = camera_status,
        .torch_mode_status_change = torch_status,
    };
    stage = "module-callbacks";
    if (module->set_callbacks && (result = module->set_callbacks(&module_callbacks)) != 0)
        goto failed_load;
    stage = "metadata-symbols";
    void *meta = dlopen("libcamera_metadata.so", RTLD_NOW | RTLD_LOCAL);
    if (!meta) goto failed_load;
    find_entry = dlsym(meta, "find_camera_metadata_ro_entry");
    entry_count = dlsym(meta, "get_camera_metadata_entry_count");
    if (!find_entry || !entry_count) goto failed_load;
    metadata.clone = dlsym(meta, "clone_camera_metadata");
    metadata.find = dlsym(meta, "find_camera_metadata_entry");
    metadata.update = dlsym(meta, "update_camera_metadata_entry");
    metadata.add = dlsym(meta, "add_camera_metadata_entry");
    metadata.free = dlsym(meta, "free_camera_metadata");
    metadata.allocate = dlsym(meta, "allocate_camera_metadata");
    metadata.append = dlsym(meta, "append_camera_metadata");
    metadata.data_count = dlsym(meta, "get_camera_metadata_data_count");
    dprintf(1, "marble_camera_frame_module=ready|cameras=%d|pid=%d\n", cameras, getpid());
    return true;

failed_load:
    dprintf(2, "marble_camera_frame=blocked|stage=%s|status=%d\n", stage, result);
    return false;
}

static unsigned select_mode(const camera_info_t *info, unsigned requested)
{
    if (!requested) return 0;
    camera_metadata_ro_entry_t entry;
    if (find_entry(info->static_camera_characteristics,
            ANDROID_SCALER_AVAILABLE_STREAM_CONFIGURATIONS, &entry) ||
        entry.count % 4) return 0;
    const struct marble_mode *mode = &marble_modes[requested];
    for (size_t i = 0; i < entry.count; i += 4) {
        if (entry.data.i32[i] == HAL_PIXEL_FORMAT_YCbCr_420_888 &&
            entry.data.i32[i + 1] == (int32_t)mode->width &&
            entry.data.i32[i + 2] == (int32_t)mode->height &&
            entry.data.i32[i + 3] == ANDROID_SCALER_AVAILABLE_STREAM_CONFIGURATIONS_OUTPUT)
            return requested;
    }
    return 0;
}

static int set_metadata(camera_metadata_t *settings, uint32_t tag, const void *value, size_t count)
{
    camera_metadata_entry_t entry;
    if (metadata.find(settings, tag, &entry) == 0)
        return metadata.update(settings, entry.index, value, count, NULL);
    return metadata.add(settings, tag, value, count);
}

static camera_metadata_t *tune_preview(const camera_metadata_t *settings,
    const camera_metadata_t *characteristics, const char *id)
{
    int32_t fps[] = {0, 30};
    uint8_t ois = 0;
    bool fixed = false;
    camera_metadata_ro_entry_t entry;
    if (find_entry(characteristics, ANDROID_CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES, &entry) == 0) {
        for (size_t i = 0; i + 1 < entry.count; i += 2) {
            int32_t min = entry.data.i32[i], max = entry.data.i32[i + 1];
            dprintf(1, "marble_camera_ae_range=available|id=%s|fps=%d,%d\n", id, min, max);
            if (max == 30 && min >= 15 && min <= 24 && min > fps[0]) fps[0] = min;
            if (max == 30 && min == 30) fixed = true;
        }
    }
    if (!fps[0] && fixed) fps[0] = 30;
    if (find_entry(characteristics, ANDROID_LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION, &entry) == 0) {
        for (size_t i = 0; i < entry.count; ++i) {
            dprintf(1, "marble_camera_ois=available|id=%s|mode=%u\n", id, entry.data.u8[i]);
            if (entry.data.u8[i] == ANDROID_LENS_OPTICAL_STABILIZATION_MODE_ON)
                ois = ANDROID_LENS_OPTICAL_STABILIZATION_MODE_ON;
        }
    }
    if ((!fps[0] && !ois) || !metadata.clone || !metadata.find || !metadata.update ||
            !metadata.add || !metadata.free) goto stock;
    camera_metadata_t *tuned = metadata.clone(settings);
    if (!tuned) goto stock;
    bool missing_fps = fps[0] && metadata.find(tuned, ANDROID_CONTROL_AE_TARGET_FPS_RANGE, &(camera_metadata_entry_t){0});
    bool missing_ois = ois && metadata.find(tuned, ANDROID_LENS_OPTICAL_STABILIZATION_MODE, &(camera_metadata_entry_t){0});
    if (missing_fps || missing_ois) {
        /* A clone has no spare capacity for entries absent from the template. */
        if (!metadata.allocate || !metadata.append || !metadata.data_count) goto free_tuned;
        camera_metadata_t *expanded = metadata.allocate(entry_count(tuned) + missing_fps + missing_ois,
            metadata.data_count(tuned) + 16);
        if (!expanded) goto free_tuned;
        int rc = metadata.append(expanded, tuned);
        metadata.free(tuned);
        tuned = expanded;
        if (rc) goto free_tuned;
    }
    if ((fps[0] && set_metadata(tuned, ANDROID_CONTROL_AE_TARGET_FPS_RANGE, fps, 2)) ||
            (ois && set_metadata(tuned, ANDROID_LENS_OPTICAL_STABILIZATION_MODE, &ois, 1)))
        goto free_tuned;
    if (!fps[0] && !find_entry(tuned, ANDROID_CONTROL_AE_TARGET_FPS_RANGE, &entry) && entry.count == 2) {
        fps[0] = entry.data.i32[0];
        fps[1] = entry.data.i32[1];
    }
    dprintf(1, "marble_camera_tuning=ready|id=%s|fps=%d,%d|ois=%d\n", id, fps[0], fps[0] ? fps[1] : 0, ois);
    return tuned;
free_tuned:
    metadata.free(tuned);
stock:
    dprintf(1, "marble_camera_tuning=stock|id=%s\n", id);
    return NULL;
}

static float read_zoom_caps(const camera_metadata_t *characteristics, const char *id, int32_t active[4])
{
    camera_metadata_ro_entry_t entry;
    if (!find_entry(characteristics, ANDROID_SENSOR_INFO_ACTIVE_ARRAY_SIZE, &entry) && entry.count == 4)
        memcpy(active, entry.data.i32, 4 * sizeof(*active));
    float limit = 1.0f;
    if (active[2] >= 2 && active[3] >= 2 && metadata.clone && metadata.find &&
            metadata.update && metadata.add && metadata.free &&
            metadata.allocate && metadata.append && metadata.data_count &&
            !find_entry(characteristics, ANDROID_SCALER_AVAILABLE_MAX_DIGITAL_ZOOM, &entry) &&
            entry.count == 1 && entry.data.f[0] >= 1.0f && entry.data.f[0] <= UINT16_MAX / 100.0f)
        limit = entry.data.f[0];
    dprintf(1, "marble_camera_zoom=caps|id=%s|active=%d,%d,%d,%d|max_zoom=%.2f\n",
        id, active[0], active[1], active[2], active[3], limit);
    return limit;
}

static void zoom_crop(const int32_t active[4], unsigned zoom, int32_t crop[4])
{
    for (unsigned axis = 0; axis < 2; ++axis) {
        int32_t size = active[axis + 2];
        int32_t extent = size;
        if (zoom > MARBLE_ZOOM_1X) {
            extent = (int64_t)size * MARBLE_ZOOM_1X / zoom;
            /* Align the extent to a pair of pixels without exceeding the array
             * or shrinking the HAL's minimum crop. Keep the exact center. */
            if (extent < 2) extent = 2;
            extent = extent == size ? size & ~1 : (extent + 1) & ~1;
        }
        /* The crop origin is relative to the active array's top-left pixel. */
        crop[axis] = (size - extent) / 2;
        crop[axis + 2] = extent;
    }
}

static camera_metadata_t *zoom_settings(const camera_metadata_t *base, const int32_t crop[4])
{
    camera_metadata_ro_entry_t entry;
    camera_metadata_t *copy;
    if (!find_entry(base, ANDROID_SCALER_CROP_REGION, &entry) && entry.count == 4) {
        copy = metadata.clone(base);
        if (!copy) return NULL;
    } else {
        copy = metadata.allocate(entry_count(base) + 1, metadata.data_count(base) + 4 * sizeof(*crop));
        if (!copy) return NULL;
        if (metadata.append(copy, base)) goto error;
    }
    if (!set_metadata(copy, ANDROID_SCALER_CROP_REGION, crop, 4)) return copy;
error:
    metadata.free(copy);
    return NULL;
}

struct crop_settings {
    camera_metadata_t *metadata;
    uint32_t last_frame;
    struct crop_settings *next;
};

static void free_crop_settings(struct crop_settings **settings)
{
    struct crop_settings *old = *settings;
    *settings = old->next;
    metadata.free(old->metadata);
    free(old);
}

/* Called with camera_lock held. */
static bool await_buffer(struct in_flight_frame *frame, bool still)
{
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    deadline.tv_sec += 6;
    while (!stopped && !failed && (!frame->buffer_ready ||
            (still && (!frame->shutter || frame->partial < partial_count)))) {
        if (pthread_cond_timedwait(&camera_event, &camera_lock, &deadline)) return false;
    }
    return !stopped && !failed;
}

static void frame_metrics(const char *step, const char *id, unsigned frames, int64_t first,
    int64_t last, unsigned captured, unsigned dropped)
{
    int64_t elapsed = last - first;
    dprintf(1, "marble_camera_frame_step=%s|id=%s|pid=%d|frames=%u|ms=%lld|fps=%.1f|captured=%u|dropped=%u\n",
        step, id, getpid(), frames, (long long)elapsed,
        elapsed > 0 ? (frames - 1) * 1000.0 / elapsed : 0.0, captured, dropped);
}

/* Returns -1 when a broken device cannot be safely reused. */
static int capture_session(const char *id, int client, unsigned requested, enum transport transport,
    bool zoom_handshake, unsigned initial_zoom)
{
    const char *stage = "static-metadata";
    int result = -1;
    bool submitted = false, teardown_failed = false, vga_retry = false, reader_started = false;
    unsigned created = 0, frames = 0, captured = 0, dropped = 0;
    int64_t first = 0, last = 0;
    uint32_t next = FRAME, ordered = FRAME;
    int shm_fd = -1, wake[] = {-1, -1};
    size_t stride = 0, total = 0;
    unsigned char *shm = MAP_FAILED;
    pthread_t reader;
    struct client_commands commands;
    camera_metadata_t *tuned = NULL;
    struct crop_settings *current = NULL, *retired = NULL;
    unsigned applied_zoom_x100 = 0;
    camera3_device_t *device = NULL;
    hw_device_t *hardware = NULL;
    camera_info_t info = {0};
    stopped = failed = closing = fire_next = false;
    partial_count = 1;
    last_submitted = last_shutter = last_final_result = flash_frame = 0;
    shutter_time = 0;
    free_slots = (1u << MARBLE_SHM_SLOTS) - 1;
    memset(in_flight_ring, 0, sizeof(in_flight_ring));
    if (peer_lost(client)) return 0;
    if (module->get_camera_info(id[0] - '0', &info)) goto cleanup;
    dprintf(1, "marble_camera_info=ready|id=%s|facing=%d|orientation=%d\n", id, info.facing, info.orientation);
    if (!info.static_camera_characteristics) goto cleanup;
    unsigned mode = select_mode(&info, requested);
    width = marble_modes[mode].width;
    height = marble_modes[mode].height;
    frame_bytes = (size_t)width * height * 3 / 2;
    if (frame_bytes > sizeof(nv12)) goto cleanup;
    if (mode != requested)
        dprintf(1, "marble_camera_mode=fallback|id=%s|requested=%ux%u|actual=%ux%u\n",
            id, marble_modes[requested].width, marble_modes[requested].height, width, height);
    camera_metadata_ro_entry_t entry;
    managed = find_entry(info.static_camera_characteristics, ANDROID_INFO_SUPPORTED_BUFFER_MANAGEMENT_VERSION, &entry) == 0 &&
        entry.count == 1 && entry.data.u8[0] == ANDROID_INFO_SUPPORTED_BUFFER_MANAGEMENT_VERSION_HIDL_DEVICE_3_5;
    if (!find_entry(info.static_camera_characteristics, ANDROID_REQUEST_PARTIAL_RESULT_COUNT, &entry)) {
        if (entry.count != 1 || entry.data.i32[0] < 1) goto cleanup;
        partial_count = entry.data.i32[0];
    }
    if (peer_lost(client)) return 0;
    stage = "open";
    result = module->common.methods->open(&module->common, id, &hardware);
    if (result != 0 || !hardware) goto cleanup;
    device = (camera3_device_t *)hardware;
    static const camera3_callback_ops_t callbacks = {
        .process_capture_result = on_result,
        .notify = on_notify,
        .request_stream_buffers = request_buffers,
        .return_stream_buffers = return_buffers,
    };
    struct {
        camera3_stream_t stream;
        unsigned char hal_tail[160];
    } stream_box = {
        .stream = {
            .stream_type = CAMERA3_STREAM_OUTPUT,
            .width = width, .height = height,
            .format = HAL_PIXEL_FORMAT_YCbCr_420_888,
            .usage = GRALLOC_USAGE_SW_READ_OFTEN,
            .rotation = CAMERA3_STREAM_ROTATION_0,
            .physical_camera_id = "",
        },
    };
    camera3_stream_t *stream_ptr = &stream_box.stream;
    output_stream = stream_ptr;
    dprintf(1, "marble_camera_frame_stream_ptr=%p|sizeof=%zu\n", (void *)stream_ptr, sizeof(camera3_stream_t));
    stage = "initialize";
    result = device->ops->initialize(device, &callbacks);
    if (result != 0) goto cleanup;
    camera3_stream_t *streams[] = {stream_ptr};
    camera3_stream_configuration_t configuration = {
        .num_streams = 1, .streams = streams,
        .operation_mode = CAMERA3_STREAM_CONFIGURATION_NORMAL_MODE,
    };
    stage = "configure-stream";
    result = device->ops->configure_streams(device, &configuration);
    if (result != 0) {
        vga_retry = mode != 0;
        goto cleanup;
    }
    if (stream_ptr->width != width || stream_ptr->height != height) {
        stage = "validate-stream-size";
        vga_retry = mode != 0;
        goto cleanup;
    }
    dprintf(1, "marble_camera_frame_stream=ready|id=%s|format=%d|buffers=%u\n", id, stream_ptr->format, stream_ptr->max_buffers);
    const camera_metadata_t *settings = device->ops->construct_default_request_settings(device, CAMERA3_TEMPLATE_PREVIEW);
    stage = "preview-settings";
    if (!settings || !entry_count(settings)) goto cleanup;
    if (getenv("MARBLE_CAMERA_CONFIGURE_ONLY")) {
        stage = NULL;
        goto cleanup;
    }

    tuned = tune_preview(settings, info.static_camera_characteristics, id);
    if (tuned) settings = tuned;
    int32_t active[4] = {0};
    float max_zoom = read_zoom_caps(info.static_camera_characteristics, id, active);
    unsigned max_zoom_x100 = (unsigned)(max_zoom * 100.0f);
    requested_zoom_x100 = clamp_zoom(initial_zoom, max_zoom_x100);
    description = (AHardwareBuffer_Desc){
        .width = width, .height = height, .layers = 1,
        .format = stream_ptr->format,
        .usage = stream_ptr->usage | AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | GRALLOC_USAGE_HW_CAMERA_WRITE,
    };
    stage = "preallocate";
    if (stream_ptr->format != HAL_PIXEL_FORMAT_YCbCr_420_888 || !stream_ptr->max_buffers ||
        stream_ptr->max_buffers > MAX_BUFFERS) goto cleanup;
    dprintf(1, "marble_camera_frame_alloc=begin|usage=%llx|hal_usage=%x|count=%u|managed=%d\n",
        (unsigned long long)description.usage, stream_ptr->usage, stream_ptr->max_buffers, managed);
    if (!streaming && fsync(STDOUT_FILENO)) { stage = "persistent-log"; goto cleanup; }
    for (unsigned i = 0; i < stream_ptr->max_buffers; ++i) {
        struct frame_buffer *slot = &pool[i];
        stage = "preallocate";
        result = allocate_buffer(&description, &slot->object);
        if (slot->object) ++created;
        if (result || !slot->object) goto cleanup;
        stage = "native-handle";
        slot->handle = native_handle(slot->object);
        if (!slot->handle || slot->handle->numFds <= 0) goto cleanup;
        for (int j = 0; j < slot->handle->numFds; ++j)
            if (fcntl(slot->handle->data[j], F_GETFD) < 0) goto cleanup;
        stage = "preflight-planes";
        AHardwareBuffer_Planes p = {0};
        result = lock_planes(slot->object, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1, NULL, &p);
        if (result) goto cleanup;
        bool valid = valid_planes(&p);
        result = unlock(slot->object, NULL);
        if (result || !valid) goto cleanup;
        if (!i) dprintf(1, "marble_camera_planes=ready|fds=%d|rows=%u,%u,%u|pixels=%u,%u,%u|uv_order=%s\n",
            slot->handle->numFds, p.planes[0].rowStride, p.planes[1].rowStride, p.planes[2].rowStride,
            p.planes[0].pixelStride, p.planes[1].pixelStride, p.planes[2].pixelStride,
            ((const char *[]){"planar", "nv12", "nv21"})[chroma_order(&p)]);
    }
    pthread_mutex_lock(&camera_lock);
    allocated_count = created;
    pthread_mutex_unlock(&camera_lock);
    unsigned depth = streaming && managed && created > 1 ? created - 1 : 1;
    if (depth > PIPELINE_DEPTH) depth = PIPELINE_DEPTH;
    buffer_handle_t empty = NULL;
    camera3_stream_buffer_t output = {
        .stream = stream_ptr, .buffer = managed ? &empty : &pool[0].handle,
        .status = CAMERA3_BUFFER_STATUS_OK, .acquire_fence = -1, .release_fence = -1,
    };
    camera3_capture_request_t request = {
        .settings = settings, .num_output_buffers = 1, .output_buffers = &output,
    };
    if (!streaming) dl_iterate_phdr(library_address, NULL);
    dprintf(1, "marble_camera_frame_step=armed|managed=%d|usage=%llx|max_buffers=%u|partial=%u|settings=%zu|pipeline_depth=%u\n",
        managed, (unsigned long long)description.usage, created, partial_count, entry_count(settings), depth);
    if (!streaming && fsync(STDOUT_FILENO)) { stage = "persistent-log"; goto cleanup; }
    if (!streaming) sync();

    if (transport == SHM_FRAMES) {
        stride = marble_slot_stride(frame_bytes, getpagesize());
        total = stride * MARBLE_SHM_SLOTS;
        shm_fd = syscall(SYS_memfd_create, "marble-cam", MFD_CLOEXEC | MFD_ALLOW_SEALING);
        if (shm_fd >= 0 && ftruncate(shm_fd, total) == 0)
            shm = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, shm_fd, 0);
        /* Retain the producer's existing writable map and deny new writers. */
        const int seals = F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL | F_SEAL_FUTURE_WRITE;
        if (shm == MAP_FAILED || fcntl(shm_fd, F_ADD_SEALS, seals) < 0) {
            dprintf(2, "marble_camera_transport=unavailable|id=%s|errno=%d\n", id, errno);
            send_mode(client, mode, -1);
            goto disconnected;
        }
    }
    if (transport != LEGACY && !send_mode(client, mode, shm_fd)) goto disconnected;
    if (zoom_handshake && !send_zoom_limit(client, max_zoom)) goto disconnected;
    if (streaming) {
        stage = "client-reader";
        if (pipe2(wake, O_CLOEXEC) < 0) goto cleanup;
        commands = (struct client_commands){client, wake[0], transport, id[0] == '0', max_zoom_x100};
        if ((result = pthread_create(&reader, NULL, read_client, &commands)) != 0) goto cleanup;
        reader_started = true;
        if (transport == SHM_FRAMES)
            dprintf(1, "marble_camera_stream=ready|id=%s|transport=shm|slots=%u|seals=ok|pipeline_depth=%u\n",
                id, MARBLE_SHM_SLOTS, depth);
    }

    unsigned in_flight = 0;
    int pending_slot = -1;
    bool pending_frame = false, capture_flash = false;
    for (;;) {
        /* Refill the hardware queue before publishing the preceding frame. */
        while (in_flight < depth && next) {
            pthread_mutex_lock(&camera_lock);
            if (stopped || failed) {
                pthread_mutex_unlock(&camera_lock);
                break;
            }
            unsigned zoom = requested_zoom_x100;
            uint32_t final_result = last_final_result;
            struct in_flight_frame *submission = &in_flight_ring[next % INFLIGHT_MAX];
            *submission = (struct in_flight_frame){.number = next, .index = -1, .fence = -1,
                .capture_flash = fire_next};
            if (fire_next) flash_frame = next;
            fire_next = false;
            last_submitted = next;
            if (!managed) pool[0].held = true;
            pthread_mutex_unlock(&camera_lock);

            /* Final metadata is FIFO and can trail the returned image. Wait
             * for a later final result and the old request's drained fence. */
            for (struct crop_settings **old = &retired; *old;) {
                if ((*old)->last_frame < ordered && (*old)->last_frame < final_result)
                    free_crop_settings(old);
                else
                    old = &(*old)->next;
            }
            bool crop_changed = max_zoom > 1.0f && zoom != applied_zoom_x100;
            int32_t crop[4];
            if (crop_changed) {
                stage = "zoom-settings";
                zoom_crop(active, zoom, crop);
                struct crop_settings *updated = calloc(1, sizeof(*updated));
                if (!updated) goto cleanup;
                updated->metadata = zoom_settings(settings, crop);
                if (!updated->metadata) {
                    free(updated);
                    goto cleanup;
                }
                if (current) {
                    current->last_frame = next - 1;
                    current->next = retired;
                    retired = current;
                }
                current = updated;
                request.settings = current->metadata;
            }
            alarm(20);
            stage = "submit";
            submitted = true;
            request.frame_number = next++;
            result = device->ops->process_capture_request(device, &request);
            if (result) goto cleanup;
            ++in_flight;
            if (crop_changed) {
                applied_zoom_x100 = zoom;
                dprintf(1, "marble_camera_zoom=applied|id=%s|zoom=%.2f|crop=%d,%d,%d,%d\n",
                    id, zoom / 100.0, crop[0], crop[1], crop[2], crop[3]);
            }
        }
        pthread_mutex_lock(&camera_lock);
        bool stop = stopped, error = failed;
        pthread_mutex_unlock(&camera_lock);
        if (stop) break;
        if (error) { stage = "camera-result"; goto cleanup; }

        if (pending_frame) {
            stage = "write-frame";
            bool delivered = true;
            if (transport == SHM_FRAMES) {
                const unsigned char desc[] = {capture_flash ? 'F' : 'V', (unsigned char)pending_slot};
                ssize_t sent;
                do sent = send(client, desc, sizeof(desc), MSG_NOSIGNAL | MSG_DONTWAIT);
                while (sent < 0 && errno == EINTR);
                if (sent < 0 && errno == EAGAIN) {
                    pthread_mutex_lock(&camera_lock);
                    free_slots |= 1u << pending_slot;
                    pthread_mutex_unlock(&camera_lock);
                    delivered = false;
                    ++dropped;
                } else if (sent != sizeof(desc)) {
                    break;
                }
            } else if (streaming) {
                if (!send_socket_frame(client, transport == SOCKET_FRAMES, capture_flash)) break;
            } else if (!save_still()) {
                goto cleanup;
            }
            if (delivered) {
                last = now_ms();
                if (++frames == 1) {
                    first = last;
                    dprintf(1, "marble_camera_frame=ready|id=%s|size=%dx%d|format=NV12\n", id, width, height);
                }
                if (frames % 120 == 0) frame_metrics("streaming", id, frames, first, last, captured, dropped);
            }
            pending_frame = false;
        }
        if (!in_flight) break;

        stage = "await-frame";
        pthread_mutex_lock(&camera_lock);
        struct in_flight_frame *frame = &in_flight_ring[ordered % INFLIGHT_MAX];
        if (!await_buffer(frame, !streaming)) {
            stop = stopped;
            pthread_mutex_unlock(&camera_lock);
            if (stop) break;
            goto cleanup;
        }
        int index = frame->index, fence = frame->fence;
        capture_flash = frame->capture_flash;
        frame->fence = -1;
        pending_slot = -1;
        if (transport == SHM_FRAMES && free_slots &&
                (capture_flash || !(flash_frame || fire_next) || (free_slots & (free_slots - 1)))) {
            pending_slot = __builtin_ctz(free_slots);
            free_slots &= ~(1u << pending_slot);
        }
        if (flash_frame == ordered) flash_frame = 0;
        pthread_mutex_unlock(&camera_lock);

        stage = "release-fence";
        if (index < 0 || !wait_fence(fence, client)) {
            if (peer_lost(client)) break;
            goto cleanup;
        }
        ++captured;
        if (transport != SHM_FRAMES || pending_slot >= 0) {
            AHardwareBuffer *buffer = pool[index].object;
            AHardwareBuffer_Planes planes = {0};
            stage = "read-planes";
            result = lock_planes(buffer, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1, NULL, &planes);
            if (result) goto cleanup;
            bool valid = valid_planes(&planes);
            int64_t begin = ordered == FRAME ? now_us() : 0;
            if (valid) pack_nv12(&planes, pending_slot >= 0 ? shm + pending_slot * stride : nv12);
            if (begin) dprintf(1, "marble_camera_pack=ready|id=%s|frame=%u|pack_us=%lld\n",
                id, ordered, (long long)(now_us() - begin));
            result = unlock(buffer, NULL);
            if (result || !valid) goto cleanup;
            pending_frame = true;
        } else {
            ++dropped;
        }
        pthread_mutex_lock(&camera_lock);
        pool[index].held = false;
        pthread_mutex_unlock(&camera_lock);
        --in_flight;
        ++ordered;
        if (!streaming) next = 0;
    }

disconnected:
    stage = NULL;
cleanup:
    alarm(15);
    if (stage) dprintf(2, "marble_camera_frame=blocked|stage=%s|status=%d\n", stage, result);
    if (reader_started) {
        close(wake[1]);
        wake[1] = -1;
        pthread_join(reader, NULL);
    }
    if (wake[0] >= 0) close(wake[0]);
    if (wake[1] >= 0) close(wake[1]);
    if (device) {
        pthread_mutex_lock(&camera_lock);
        closing = true;
        pthread_mutex_unlock(&camera_lock);
        dprintf(1, "marble_camera_frame_step=close|submitted=%d\n", submitted);
        if (submitted && device->ops->flush && device->ops->flush(device)) {
            teardown_failed = true;
            dprintf(2, "marble_camera_frame=blocked|stage=flush\n");
        }
        int close_status = device->common.close(&device->common);
        if (close_status != 0) {
            dprintf(2, "marble_camera_frame=blocked|stage=close|status=%d\n", close_status);
            teardown_failed = true;
        }
        for (unsigned i = 0; i < INFLIGHT_MAX; ++i) {
            const struct in_flight_frame *frame = &in_flight_ring[i];
            if (frame->number && frame->fence >= 0 && !wait_fence(frame->fence, -1)) {
                teardown_failed = true;
                dprintf(2, "marble_camera_frame=blocked|stage=drain-fence|frame=%u\n", frame->number);
            }
        }
        if (!teardown_failed) frame_metrics("closed", id, frames, first, last, captured, dropped);
    }
    /* An unsuccessful flush/close retires the worker. Its HAL may still be
     * using these settings, so leave their reclamation to process exit. */
    if (!teardown_failed) {
        if (current) free_crop_settings(&current);
        while (retired) free_crop_settings(&retired);
        if (tuned) metadata.free(tuned);
    }
    allocated_count = 0;
    output_stream = NULL;
    for (unsigned i = 0; i < created; ++i) {
        release_buffer(pool[i].object);
        pool[i] = (struct frame_buffer){0};
    }
    if (shm != MAP_FAILED) munmap(shm, total);
    if (shm_fd >= 0) close(shm_fd);
    alarm(0);
    if (vga_retry && !teardown_failed && !peer_lost(client))
        return capture_session(id, client, 0, transport, zoom_handshake, initial_zoom);
    return teardown_failed ? -1 : stage != NULL;
}

static int receive_client(void)
{
    char tag;
    struct iovec body = {.iov_base = &tag, .iov_len = 1};
    union {
        struct cmsghdr align;
        char bytes[CMSG_SPACE(sizeof(int))];
    } ancillary = {0};
    struct msghdr msg = {
        .msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    do {
        msg.msg_controllen = sizeof(ancillary.bytes);
        if (recvmsg(CONTROL, &msg, MSG_CMSG_CLOEXEC) != 1) return -1;
        /* The peer may have disconnected while a flash ack was in transit. */
    } while (tag == 'A' && !msg.msg_controllen);
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    if (!cmsg || cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS ||
        cmsg->cmsg_len != CMSG_LEN(sizeof(int))) return -1;
    int client;
    memcpy(&client, CMSG_DATA(cmsg), sizeof(client));
    if (tag != 'C' || (msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC))) {
        close(client);
        return -1;
    }
    return client;
}

static int run_daemon(void)
{
    streaming = true;
    /* Common module setup may load CamX and its algorithms, but opening a
     * camera3_device_t is exclusively capture_session()'s responsibility. */
    alarm(45);
    if (!load_module()) return 1;
    alarm(0);
    if (send(CONTROL, "R", 1, MSG_NOSIGNAL) != 1) return 0;

    for (;;) {
        int client = receive_client();
        if (client < 0) return 0;
        int result = 0;
        uint8_t request[6];
        size_t received = 0, needed = 1;
        const int64_t deadline = now_ms() + 5000;
        while (received < needed) {
            struct pollfd fds[] = {
                {.fd = client, .events = POLLIN | POLLRDHUP},
                {.fd = CONTROL, .events = POLLHUP},
            };
            int64_t left = deadline - now_ms();
            if (left <= 0) break;
            int rc = poll(fds, 2, (int)left);
            if (rc < 0 && errno == EINTR) continue;
            if (rc <= 0 || fds[1].revents || fds[0].revents != POLLIN) break;
            ssize_t n = recv(client, request + received, needed - received, MSG_DONTWAIT);
            if (n < 0 && (errno == EAGAIN || errno == EINTR)) continue;
            if (n <= 0) break;
            received += (size_t)n;
            if (request[0] == 'm' || request[0] == 's') needed = 6;
            else if (request[0] == 'M' || request[0] == 'S') needed = 3;
        }
        if (received == needed) {
            bool framed = needed > 1, zoom_handshake = needed == 6;
            char id[2] = {request[framed ? 1 : 0], 0};
            unsigned mode = framed ? (unsigned)(request[2] - 'a') : 0;
            enum transport transport = !framed ? LEGACY :
                (request[0] == 'S' || request[0] == 's') ? SHM_FRAMES : SOCKET_FRAMES;
            unsigned initial_zoom = zoom_handshake ? (unsigned)request[4] << 8 | request[5] : MARBLE_ZOOM_1X;
            if ((id[0] == '0' || id[0] == '1') && mode < MARBLE_MODE_COUNT &&
                    (!zoom_handshake || request[3] == 'Z')) {
                alarm(45);
                result = capture_session(id, client, mode, transport, zoom_handshake, initial_zoom);
                alarm(0);
            }
        }
        close(client);
        /* Closing/flushing the device and releasing its buffers precedes this ack. */
        if (result < 0) return 1;
        if (send(CONTROL, "D", 1, MSG_NOSIGNAL) != 1) return 0;
    }
}

int main(void)
{
    /* The probe is built with Linux GCC and loaded by Bionic. Use the kernel ABI. */
    const struct {
        void (*handler)(int, siginfo_t *, void *);
        unsigned long flags;
        void *restorer;
        uint64_t mask;
    } action = { .handler = crash_handler, .flags = SA_SIGINFO };
    if (syscall(SYS_rt_sigaction, SIGSEGV, &action, NULL, sizeof(action.mask)) != 0) _exit(2);
    if (syscall(SYS_rt_sigaction, SIGABRT, &action, NULL, sizeof(action.mask)) != 0) _exit(2);
    /* The device is closed explicitly. Avoid unrelated vendor .fini callbacks. */
    if (getenv("MARBLE_CAMERA_DAEMON")) _exit(run_daemon());
    alarm(45);
    const char *id = getenv("MARBLE_CAMERA_FRAME_ID");
    if (!id || (id[0] != '0' && id[0] != '1') || id[1] != '\0') id = "0";
    if (!load_module()) _exit(1);
    _exit(capture_session(id, -1, 0, LEGACY, false, MARBLE_ZOOM_1X) != 0);
}
