#define _GNU_SOURCE
#include <android/hardware_buffer.h>
#include <dlfcn.h>
#include <hardware/camera3.h>
#include <link.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <sys/ucontext.h>
#include <time.h>
#include <unistd.h>

enum { FRAME = 1, WIDTH = 640, HEIGHT = 480, MAX_BUFFERS = 16 };
static atomic_bool shutter, buffer_ready, metadata_ready, failed;
static atomic_int release_fence = -1;
static atomic_int completed_index = -1;
static atomic_uint allocated_count;
static camera3_stream_t *output_stream;
static AHardwareBuffer_Desc description;
static int (*allocate_buffer)(const AHardwareBuffer_Desc *, AHardwareBuffer **);
static void (*release_buffer)(AHardwareBuffer *);
static const native_handle_t *(*native_handle)(const AHardwareBuffer *);
static struct frame_buffer {
    AHardwareBuffer *object;
    buffer_handle_t handle;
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
    uintptr_t current = regs->regs[29];
    uintptr_t upper = (regs->sp & ~(uintptr_t)4095) + 4096;
    static const char frames[] = "marble_camera_frame_crash=stack-lr\n";
    write(2, frames, sizeof(frames) - 1);
    while (current >= regs->sp && current < upper - 16 && (current & 15) == 0) {
        const uintptr_t *words = (void *)current;
        print_hex(words[1]);
        if (words[0] <= current) break;
        current = words[0];
    }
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
    *returned = 0;
    if (count != 1 || requests[0].stream != output_stream || !results[0].output_buffers) {
        return CAMERA3_BUF_REQ_FAILED_ILLEGAL_ARGUMENTS;
    }
    unsigned index = atomic_load(&allocated_count);
    unsigned requested = requests[0].num_buffers_requested;
    dprintf(1, "marble_camera_frame_hal_buffers=request|count=%u|allocated=%u\n", requested, index);
    if (!requested || requested > MAX_BUFFERS - index) return CAMERA3_BUF_REQ_FAILED_UNKNOWN;
    for (unsigned i = 0; i < requested; ++i) {
        struct frame_buffer *slot = &pool[index + i];
        int result = allocate_buffer(&description, &slot->object);
        if (result != 0 || !slot->object || !(slot->handle = native_handle(slot->object))) {
            dprintf(2,
                "marble_camera_frame_alloc=failed|status=%d|index=%u|width=%u|height=%u|format=%u|usage=%llx|object=%p\n",
                result, index + i, description.width, description.height,
                description.format, (unsigned long long)description.usage,
                (void *)slot->object);
            for (unsigned j = 0; j <= i; ++j) {
                if (pool[index + j].object) release_buffer(pool[index + j].object);
                pool[index + j] = (struct frame_buffer){0};
            }
            return CAMERA3_BUF_REQ_FAILED_UNKNOWN;
        }
        dprintf(1, "marble_camera_frame_alloc=ready|index=%u|handle_fds=%d\n",
            index + i, slot->handle ? slot->handle->numFds : -1);
        results[0].output_buffers[i] = (camera3_stream_buffer_t){
            .stream = output_stream, .buffer = &slot->handle, .status = CAMERA3_BUFFER_STATUS_OK,
            .acquire_fence = -1, .release_fence = -1,
        };
    }
    atomic_store(&allocated_count, index + requested);
    results[0].stream = output_stream;
    results[0].status = CAMERA3_PS_BUF_REQ_OK;
    results[0].num_output_buffers = requested;
    *returned = 1;
    return CAMERA3_BUF_REQ_OK;
}

static void return_buffers(const camera3_callback_ops_t *callbacks, uint32_t count,
    const camera3_stream_buffer_t *const *buffers)
{
    (void)callbacks;
    dprintf(1, "marble_camera_frame_hal_buffers=return-unused|count=%u\n", count);
    for (uint32_t i = 0; i < count; ++i) {
        if (buffers[i] && buffers[i]->release_fence >= 0) close(buffers[i]->release_fence);
    }
}

static void on_result(const camera3_callback_ops_t *callbacks, const camera3_capture_result_t *result)
{
    (void)callbacks;
    if (!result || result->frame_number != FRAME) return;
    if (result->result) atomic_store(&metadata_ready, true);
    if (result->num_output_buffers != 1 || !result->output_buffers) return;
    const camera3_stream_buffer_t *buffer = &result->output_buffers[0];
    int index = -1;
    for (unsigned i = 0; buffer->buffer && i < atomic_load(&allocated_count); ++i) {
        if (*buffer->buffer == pool[i].handle) {
            index = i;
            break;
        }
    }
    if (buffer->status != CAMERA3_BUFFER_STATUS_OK || index < 0) atomic_store(&failed, true);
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
    } else if (msg->type == CAMERA3_MSG_SHUTTER && msg->message.shutter.frame_number == FRAME) {
        atomic_store(&shutter, msg->message.shutter.timestamp != 0);
    }
}

static int run(void)
{
    const char *stage = "load";
    int result = -1;
    bool submitted = false;
    camera3_device_t *device = NULL;
    void *vendor = dlopen("/vendor/lib64/hw/camera.xiaomi.so", RTLD_NOW | RTLD_LOCAL);
    void *window = dlopen("libnativewindow.so", RTLD_NOW | RTLD_LOCAL);
    if (!vendor || !window) {
        dprintf(2, "marble_camera_frame=blocked|stage=load|error=%s\n", dlerror());
        return 1;
    }
    camera_module_t *module = dlsym(vendor, "HMI");
    allocate_buffer = dlsym(window, "AHardwareBuffer_allocate");
    int (*lock_planes)(AHardwareBuffer *, uint64_t, int32_t, const ARect *, AHardwareBuffer_Planes *) =
        dlsym(window, "AHardwareBuffer_lockPlanes");
    int (*unlock)(AHardwareBuffer *, int32_t *) = dlsym(window, "AHardwareBuffer_unlock");
    native_handle = dlsym(window, "AHardwareBuffer_getNativeHandle");
    release_buffer = dlsym(window, "AHardwareBuffer_release");
    stage = "resolve";
    if (!module || !allocate_buffer || !lock_planes || !unlock || !native_handle || !release_buffer) goto cleanup;

    stage = "module-init";
    if (module->init && (result = module->init()) != 0) goto cleanup;
    int cameras = module->get_number_of_cameras();
    dprintf(1, "marble_camera_frame_module=ready|cameras=%d\n", cameras);
    if (cameras < 2) goto cleanup;
    static const camera_module_callbacks_t module_callbacks = {
        .camera_device_status_change = camera_status,
        .torch_mode_status_change = torch_status,
    };
    stage = "module-callbacks";
    if (module->set_callbacks && (result = module->set_callbacks(&module_callbacks)) != 0) goto cleanup;

    const char *id = getenv("MARBLE_CAMERA_FRAME_ID");
    if (!id || (id[0] != '0' && id[0] != '1') || id[1] != '\0') id = "0";
    hw_device_t *hardware = NULL;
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
    camera3_stream_t stream = {
        .stream_type = CAMERA3_STREAM_OUTPUT,
        .width = WIDTH, .height = HEIGHT,
        .format = HAL_PIXEL_FORMAT_YCbCr_420_888,
        .usage = GRALLOC_USAGE_SW_READ_OFTEN,
        .rotation = CAMERA3_STREAM_ROTATION_0,
    };
    output_stream = &stream;
    stage = "initialize";
    result = device->ops->initialize(device, &callbacks);
    if (result != 0) goto cleanup;
    camera3_stream_t *streams[] = {&stream};
    camera3_stream_configuration_t configuration = {
        .num_streams = 1, .streams = streams,
        .operation_mode = CAMERA3_STREAM_CONFIGURATION_NORMAL_MODE,
    };
    stage = "configure-stream";
    result = device->ops->configure_streams(device, &configuration);
    if (result != 0) goto cleanup;
    dprintf(1, "marble_camera_frame_stream=ready|id=%s|format=%d|buffers=%u\n", id, stream.format, stream.max_buffers);
    const camera_metadata_t *settings = device->ops->construct_default_request_settings(device, CAMERA3_TEMPLATE_PREVIEW);
    stage = "preview-settings";
    if (!settings) goto cleanup;
    if (getenv("MARBLE_CAMERA_CONFIGURE_ONLY")) {
        stage = NULL;
        goto cleanup;
    }

    description = (AHardwareBuffer_Desc){
        .width = WIDTH, .height = HEIGHT, .layers = 1,
        .format = stream.format,
        .usage = stream.usage | AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN | GRALLOC_USAGE_HW_CAMERA_WRITE,
    };
    buffer_handle_t handle = NULL;
    camera3_stream_buffer_t output = {
        .stream = &stream, .buffer = &handle, .status = CAMERA3_BUFFER_STATUS_OK,
        .acquire_fence = -1, .release_fence = -1,
    };
    camera3_capture_request_t request = {
        .frame_number = FRAME, .settings = settings,
        .num_output_buffers = 1, .output_buffers = &output,
    };
    stage = "submit";
    dl_iterate_phdr(library_address, NULL);
    dprintf(1, "marble_camera_frame_step=submit\n");
    result = device->ops->process_capture_request(device, &request);
    if (result != 0) goto cleanup;
    submitted = true;
    dprintf(1, "marble_camera_frame_step=submitted\n");

    stage = "await-frame";
    struct timespec interval = {.tv_nsec = 10 * 1000 * 1000};
    for (unsigned attempt = 0; attempt < 600 && !atomic_load(&failed); ++attempt) {
        if (atomic_load(&buffer_ready) && atomic_load(&shutter) && atomic_load(&metadata_ready)) break;
        nanosleep(&interval, NULL);
    }
    if (atomic_load(&failed) || !atomic_load(&buffer_ready) || !atomic_load(&shutter) || !atomic_load(&metadata_ready)) goto cleanup;

    int fence = atomic_exchange(&release_fence, -1);
    if (fence >= 0) {
        struct pollfd poll_fence = {.fd = fence, .events = POLLIN};
        result = poll(&poll_fence, 1, 2000);
        close(fence);
        stage = "release-fence";
        if (result != 1 || !(poll_fence.revents & POLLIN)) goto cleanup;
    }
    stage = "lock-frame";
    AHardwareBuffer *buffer = pool[atomic_load(&completed_index)].object;
    AHardwareBuffer_Planes planes = {0};
    result = lock_planes(buffer, AHARDWAREBUFFER_USAGE_CPU_READ_OFTEN, -1, NULL, &planes);
    if (result != 0) goto cleanup;
    if (!planes.planeCount || !planes.planes[0].data || !planes.planes[0].rowStride || !planes.planes[0].pixelStride) {
        unlock(buffer, NULL);
        goto cleanup;
    }
    const unsigned char *luma = planes.planes[0].data;
    uint32_t signature = 2166136261u;
    for (unsigned y = 32; y < HEIGHT; y += 64) {
        for (unsigned x = 32; x < WIDTH; x += 64) {
            signature ^= luma[y * planes.planes[0].rowStride + x * planes.planes[0].pixelStride];
            signature *= 16777619u;
        }
    }
    unlock(buffer, NULL);
    dprintf(1, "marble_camera_frame=ready|id=%s|size=%dx%d|shutter=1|metadata=1|planes=%u|signature=%08x\n",
        id, WIDTH, HEIGHT, planes.planeCount, signature);
    stage = NULL;

cleanup:
    if (stage) dprintf(2, "marble_camera_frame=blocked|stage=%s|status=%d\n", stage, result);
    if (device) {
        dprintf(1, "marble_camera_frame_step=close|submitted=%d\n", submitted);
        if (submitted && !atomic_load(&buffer_ready) && device->ops->flush) device->ops->flush(device);
        int close_status = device->common.close(&device->common);
        if (close_status != 0) {
            dprintf(2, "marble_camera_frame=blocked|stage=close|status=%d\n", close_status);
            stage = "close";
        }
        if (!stage) dprintf(1, "marble_camera_frame_step=closed\n");
    }
    int pending_fence = atomic_exchange(&release_fence, -1);
    if (pending_fence >= 0) close(pending_fence);
    for (unsigned i = 0; i < atomic_load(&allocated_count); ++i) release_buffer(pool[i].object);
    return stage != NULL;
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
    _exit(run());
}
