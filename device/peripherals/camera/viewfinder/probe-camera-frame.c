#define _GNU_SOURCE
#include <android/hardware_buffer.h>
#include <dlfcn.h>
#include <errno.h>
#include <hardware/camera3.h>
#include <link.h>
#include <fcntl.h>
#include <string.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/ucontext.h>
#include <time.h>
#include <unistd.h>
#include "camera-wire.h"

/* This source uses Linux GCC's headers and links to Bionic. */
extern int *__errno(void);
#undef errno
#define errno (*__errno())

enum { FRAME = 1, MAX_BUFFERS = 16, CONTROL = 3 };
static camera_module_t *module;
static int (*lock_planes)(AHardwareBuffer *, uint64_t, int32_t, const ARect *, AHardwareBuffer_Planes *);
static int (*unlock)(AHardwareBuffer *, int32_t *);
static int (*find_entry)(const camera_metadata_t *, uint32_t, camera_metadata_ro_entry_t *);
static size_t (*entry_count)(const camera_metadata_t *);
static atomic_bool shutter, buffer_ready, metadata_ready, failed;
static atomic_int release_fence = -1;
static atomic_int completed_index = -1;
static atomic_uint allocated_count;
static bool managed;
static bool streaming, v3_session, rear_session, fire_next;
static atomic_uint_fast64_t shutter_time;
static unsigned partial_count = 1;
static atomic_uint frame = FRAME;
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
    atomic_bool held;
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

static camera3_buffer_request_status_t request_buffers(const camera3_callback_ops_t *callbacks,
    uint32_t count, const camera3_buffer_request_t *requests, uint32_t *returned,
    camera3_stream_buffer_ret_t *results)
{
    (void)callbacks;
    if (!returned) return CAMERA3_BUF_REQ_FAILED_ILLEGAL_ARGUMENTS;
    *returned = 0;
    if (!managed || count != 1 || !requests || !results || requests[0].stream != output_stream ||
        !results[0].output_buffers || !requests[0].num_buffers_requested)
        return CAMERA3_BUF_REQ_FAILED_ILLEGAL_ARGUMENTS;
    unsigned requested = requests[0].num_buffers_requested;
    if (!streaming || atomic_load(&frame) == FRAME)
        dprintf(1, "marble_camera_frame_hal_buffers=request|count=%u\n", requested);
    unsigned got = 0;
    unsigned slots[MAX_BUFFERS];
    for (unsigned i = 0; i < allocated_count && got < requested; ++i) {
        if (atomic_exchange(&pool[i].held, true)) continue;
        slots[got] = i;
        results[0].output_buffers[got++] = (camera3_stream_buffer_t){
            .stream = output_stream, .buffer = &pool[i].handle, .status = CAMERA3_BUFFER_STATUS_OK,
            .acquire_fence = -1, .release_fence = -1,
        };
    }
    if (got != requested) {
        for (unsigned i = 0; i < got; ++i) atomic_store(&pool[slots[i]].held, false);
        results[0].stream = output_stream;
        results[0].status = CAMERA3_PS_BUF_REQ_MAX_BUFFER_EXCEEDED;
        results[0].num_output_buffers = 0;
        *returned = 1;
        return CAMERA3_BUF_REQ_FAILED_PARTIAL;
    }
    results[0].stream = output_stream;
    results[0].status = CAMERA3_PS_BUF_REQ_OK;
    results[0].num_output_buffers = requested;
    *returned = 1;
    return CAMERA3_BUF_REQ_OK;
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
    return rc == 1 && (fds[0].revents & POLLIN) && !(fds[0].revents & (POLLERR | POLLNVAL));
}

static int buffer_index(const camera3_stream_buffer_t *buf)
{
    if (!buf || buf->stream != output_stream || !buf->buffer) return -1;
    for (unsigned i = 0; i < allocated_count; ++i) {
        if (*buf->buffer == pool[i].handle && atomic_load(&pool[i].held)) return (int)i;
    }
    return -1;
}

static void return_buffers(const camera3_callback_ops_t *callbacks, uint32_t count,
    const camera3_stream_buffer_t *const *buffers)
{
    (void)callbacks;
    dprintf(1, "marble_camera_frame_hal_buffers=return-unused|count=%u\n", count);
    for (uint32_t i = 0; i < count; ++i) {
        int slot = buffer_index(buffers[i]);
        if (!buffers[i] || !wait_fence(buffers[i]->release_fence, -1) || slot < 0)
            atomic_store(&failed, true);
        else
            atomic_store(&pool[slot].held, false);
    }
}

static void on_result(const camera3_callback_ops_t *callbacks, const camera3_capture_result_t *result)
{
    (void)callbacks;
    if (!result) return;
    bool current = result->frame_number == atomic_load(&frame);
    if (current && result->result && result->partial_result == partial_count)
        atomic_store(&metadata_ready, true);
    if (!result->num_output_buffers) return;
    if (!current || result->num_output_buffers != 1 || !result->output_buffers || atomic_load(&buffer_ready)) {
        if (result->output_buffers) {
            for (unsigned i = 0; i < result->num_output_buffers; ++i) {
                int fd = result->output_buffers[i].release_fence;
                if (fd >= 0) close(fd);
            }
        }
        atomic_store(&failed, true);
        return;
    }
    const camera3_stream_buffer_t *buffer = &result->output_buffers[0];
    int index = buffer_index(buffer);
    if (buffer->status != CAMERA3_BUFFER_STATUS_OK || index < 0) atomic_store(&failed, true);
    if (!streaming || result->frame_number == FRAME || buffer->status != CAMERA3_BUFFER_STATUS_OK)
        dprintf(1, "marble_camera_frame_hal_buffers=result|status=%d|index=%d\n", buffer->status, index);
    atomic_store(&completed_index, index);
    atomic_store(&release_fence, buffer->release_fence);
    atomic_store(&buffer_ready, true);
}

static void on_notify(const camera3_callback_ops_t *callbacks, const camera3_notify_msg_t *msg)
{
    (void)callbacks;
    if (!msg) return;
    if (msg->type == CAMERA3_MSG_ERROR) {
        dprintf(2, "marble_camera_notify=error|code=%d|frame=%u\n",
            msg->message.error.error_code, msg->message.error.frame_number);
        atomic_store(&failed, true);
    } else if (msg->type == CAMERA3_MSG_SHUTTER && msg->message.shutter.frame_number == atomic_load(&frame)) {
        uint64_t previous = atomic_exchange(&shutter_time, msg->message.shutter.timestamp);
        if (msg->message.shutter.timestamp <= previous) atomic_store(&failed, true);
        atomic_store(&shutter, true);
    }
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

static void pack_nv12(const AHardwareBuffer_Planes *planes)
{
    const AHardwareBuffer_Plane *cb = &planes->planes[1], *cr = &planes->planes[2];
    bool interleaved = cb->pixelStride == 2 && cr->pixelStride == 2 &&
        (uintptr_t)cr->data == (uintptr_t)cb->data + 1 && cb->rowStride == cr->rowStride &&
        cb->rowStride >= width;
    for (unsigned i = 0; i < (interleaved ? 2u : 3u); ++i) {
        const AHardwareBuffer_Plane *p = &planes->planes[i];
        unsigned columns = i ? width / 2 : width;
        for (unsigned y = 0; y < (i ? height / 2 : height); ++y) {
            const unsigned char *src = (const unsigned char *)p->data + (size_t)y * p->rowStride;
            unsigned char *dst = nv12 + y * width + (i ? width * height + i - 1 : 0);
            if ((!i && p->pixelStride == 1) || (i && interleaved)) {
                memcpy(dst, src, width);
                continue;
            }
            for (unsigned x = 0; x < columns; ++x)
                dst[x * (i ? 2 : 1)] = src[(size_t)x * p->pixelStride];
        }
    }
}

/* Only the active rear session may request LEDs. CamX stays in its read-only
 * chroot; dispatch applies policy and owns the hardware timer. */
static bool peer_lost(int client, int timeout)
{
    struct pollfd fds[] = {
        {.fd = client, .events = POLLIN | POLLRDHUP},
        {.fd = CONTROL, .events = POLLHUP},
    };
    int rc;
    do rc = poll(fds, 2, timeout); while (rc < 0 && errno == EINTR);
    if (!rc) return false;
    if (rc < 0 || fds[1].revents || fds[0].revents != POLLIN || !v3_session || !rear_session)
        return true;
    char command;
    ssize_t n = recv(client, &command, 1, MSG_DONTWAIT);
    if (n < 0 && (errno == EINTR || errno == EAGAIN)) return false;
    if (n != 1 || (command != 'O' && command != 'T' && command != 'F')) return true;
    if (send(CONTROL, &command, 1, MSG_NOSIGNAL) != 1) return true;
    if (command == 'F') {
        struct pollfd reply = {.fd = CONTROL, .events = POLLIN};
        if (poll(&reply, 1, 250) <= 0 || recv(CONTROL, &command, 1, MSG_DONTWAIT) != 1)
            return true;
        /* Mark the next exposure even when the LED is busy or absent. */
        fire_next = true;
    }
    return false;
}

static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static bool send_frame(int client, bool capture_flash)
{
    int64_t deadline = now_ms() + 6000;
    size_t sent = 0;
    while (sent < frame_bytes + v3_session) {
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
        size_t offset = sent - (sent && v3_session);
        const void *data = v3_session && !sent ? (const void *)&tag : nv12 + offset;
        size_t size = v3_session && !sent ? 1 : frame_bytes - offset;
        ssize_t n = send(client, data, size, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && (errno == EINTR || errno == EAGAIN)) continue;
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
    dprintf(1, "marble_camera_frame_module=ready|cameras=%d|pid=%d\n", cameras, getpid());
    return true;

failed_load:
    dprintf(2, "marble_camera_frame=blocked|stage=%s|status=%d\n", stage, result);
    return false;
}

/* Returns -1 when a broken device cannot be safely reused. */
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

static int capture_session(const char *id, int client, unsigned requested, bool v3)
{
    const char *stage = "static-metadata";
    int result = -1;
    bool submitted = false, teardown_failed = false, vga_retry = false;
    unsigned created = 0;
    camera3_device_t *device = NULL;
    hw_device_t *hardware = NULL;
    camera_info_t info = {0};
    v3_session = v3;
    rear_session = id[0] == '0';
    fire_next = false;
    partial_count = 1;
    atomic_store(&frame, FRAME);
    atomic_store(&shutter_time, 0);
    atomic_store(&buffer_ready, false);
    atomic_store(&failed, false);
    if (streaming && peer_lost(client, 0)) return 0;
    if (module->get_camera_info(id[0] - '0', &info) || !info.static_camera_characteristics) goto cleanup;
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
    if (streaming && peer_lost(client, 0)) return 0;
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
        if (!i) dprintf(1, "marble_camera_planes=ready|fds=%d|rows=%u,%u,%u|pixels=%u,%u,%u\n",
            slot->handle->numFds, p.planes[0].rowStride, p.planes[1].rowStride, p.planes[2].rowStride,
            p.planes[0].pixelStride, p.planes[1].pixelStride, p.planes[2].pixelStride);
    }
    atomic_store(&allocated_count, created);
    buffer_handle_t empty = NULL;
    camera3_stream_buffer_t output = {
        .stream = stream_ptr, .buffer = managed ? &empty : &pool[0].handle,
        .status = CAMERA3_BUFFER_STATUS_OK, .acquire_fence = -1, .release_fence = -1,
    };
    camera3_capture_request_t request = {
        .settings = settings, .num_output_buffers = 1, .output_buffers = &output,
    };
    if (!streaming) dl_iterate_phdr(library_address, NULL);
    dprintf(1, "marble_camera_frame_step=armed|managed=%d|usage=%llx|max_buffers=%u|partial=%u|settings=%zu\n",
        managed, (unsigned long long)description.usage, allocated_count, partial_count, entry_count(settings));
    if (!streaming && fsync(STDOUT_FILENO)) { stage = "persistent-log"; goto cleanup; }
    if (!streaming) sync();
    if (v3) {
        char reply = 'a' + mode;
        if (send(client, &reply, 1, MSG_NOSIGNAL | MSG_DONTWAIT) != 1) goto disconnected;
    }
    do {
        if (streaming && peer_lost(client, 0)) break;
        bool capture_flash = fire_next;
        fire_next = false;
        alarm(20);
        request.frame_number = atomic_load(&frame);
        if (!managed) atomic_store(&pool[0].held, true);
        atomic_store(&shutter, false);
        atomic_store(&metadata_ready, false);
        atomic_store(&buffer_ready, false);
        atomic_store(&completed_index, -1);
        stage = "submit";
        submitted = true;
        result = device->ops->process_capture_request(device, &request);
        if (result) goto cleanup;
        stage = "await-frame";
        struct timespec interval = {.tv_nsec = 5 * 1000 * 1000};
        const int64_t deadline = now_ms() + 6000;
        while (!atomic_load(&failed)) {
            if (atomic_load(&buffer_ready) && atomic_load(&shutter) && atomic_load(&metadata_ready)) break;
            if (now_ms() >= deadline) break;
            if (streaming) {
                if (peer_lost(client, 5)) goto disconnected;
            } else {
                nanosleep(&interval, NULL);
            }
        }
        if (streaming && peer_lost(client, 0)) break;
        if (atomic_load(&failed) || !atomic_load(&buffer_ready) || !atomic_load(&shutter) ||
            !atomic_load(&metadata_ready)) goto cleanup;
        int index = atomic_load(&completed_index);
        stage = "release-fence";
        if (index < 0 || !wait_fence(atomic_exchange(&release_fence, -1), client)) {
            if (streaming && peer_lost(client, 0)) break;
            goto cleanup;
        }
        AHardwareBuffer *buffer = pool[index].object;
        AHardwareBuffer_Planes planes = {0};
        stage = "read-planes";
        result = lock_planes(buffer, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1, NULL, &planes);
        if (result) goto cleanup;
        bool valid = valid_planes(&planes);
        if (valid) pack_nv12(&planes);
        result = unlock(buffer, NULL);
        if (result || !valid) goto cleanup;
        atomic_store(&pool[index].held, false);
        stage = "write-frame";
        if (streaming) {
            if (!send_frame(client, capture_flash)) break;
        } else if (!save_still()) goto cleanup;
        if (request.frame_number == FRAME)
            dprintf(1, "marble_camera_frame=ready|id=%s|size=%dx%d|shutter=1|metadata=1|format=NV12\n",
                id, width, height);
        atomic_fetch_add(&frame, 1);
    } while (streaming && atomic_load(&frame) != 0);
disconnected:
    stage = NULL;

cleanup:
    alarm(15);
    if (stage) dprintf(2, "marble_camera_frame=blocked|stage=%s|status=%d\n", stage, result);
    if (device) {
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
        if (!teardown_failed) dprintf(1, "marble_camera_frame_step=closed|id=%s|pid=%d|frames=%u\n",
            id, getpid(), atomic_load(&frame) - FRAME);
    }
    int pending_fence = atomic_exchange(&release_fence, -1);
    if (pending_fence >= 0) close(pending_fence);
    atomic_store(&allocated_count, 0);
    output_stream = NULL;
    for (unsigned i = 0; i < created; ++i) {
        release_buffer(pool[i].object);
        pool[i].object = NULL;
        pool[i].handle = NULL;
        atomic_store(&pool[i].held, false);
    }
    alarm(0);
    if (vga_retry && !teardown_failed && !peer_lost(client, 0))
        return capture_session(id, client, 0, v3);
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
    if (recvmsg(CONTROL, &msg, MSG_CMSG_CLOEXEC) != 1) return -1;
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
        char request[3];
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
            if (request[0] == 'M') needed = sizeof(request);
        }
        if (received == needed) {
            bool v3 = needed == sizeof(request);
            char id[2] = {request[v3 ? 1 : 0], 0};
            unsigned mode = v3 ? (unsigned)(request[2] - 'a') : 0;
            if ((id[0] == '0' || id[0] == '1') && mode < MARBLE_MODE_COUNT) {
                alarm(45);
                result = capture_session(id, client, mode, v3);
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
    _exit(capture_session(id, -1, 0, false) != 0);
}
