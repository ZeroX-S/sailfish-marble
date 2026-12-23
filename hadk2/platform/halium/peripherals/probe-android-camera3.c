// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <hardware/camera3.h>
#include <hardware/camera_common.h>
#include <inttypes.h>
#include <limits.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <sched.h>
#include <setjmp.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

#include <jpeglib.h>

static atomic_int detected_camera = -1;
static atomic_uint pending_frame;
static atomic_uint_fast64_t shutter_timestamp;
static atomic_int result_status;
static atomic_int release_fence = -1;
static atomic_int result_event = -1;

static void camera_status(const camera_module_callbacks_t *ops, int id, int status)
{
    (void)ops;
    if (status == CAMERA_DEVICE_STATUS_PRESENT)
        atomic_store(&detected_camera, id);
}

static void torch_status(const camera_module_callbacks_t *ops, const char *id, int status)
{
    (void)ops;
    (void)id;
    (void)status;
}

static bool camera_node(const char *name)
{
    const char *const prefixes[] = {"media", "video", "v4l-subdev"};
    for (size_t i = 0; i < sizeof(prefixes) / sizeof(prefixes[0]); ++i) {
        size_t prefix_len = strlen(prefixes[i]);
        if (strncmp(name, prefixes[i], prefix_len) != 0)
            continue;
        const char *number = name + prefix_len;
        return *number && number[strspn(number, "0123456789")] == '\0';
    }
    return false;
}

static int bind_camera_nodes(const char *directory)
{
    DIR *nodes = opendir(directory);
    if (!nodes)
        return -1;
    int status = 0;
    struct dirent *entry;
    while ((entry = readdir(nodes)) != NULL) {
        bool heap = strcmp(entry->d_name, "dma_heap") == 0;
        if (!heap && !camera_node(entry->d_name))
            continue;
        char source[PATH_MAX];
        char target[PATH_MAX];
        int written = snprintf(source, sizeof(source), "%s/%s", directory, entry->d_name);
        int target_length = snprintf(target, sizeof(target), "/dev/%s", entry->d_name);
        if (written < 0 || (size_t)written >= sizeof(source) ||
            target_length < 0 || (size_t)target_length >= sizeof(target)) {
            errno = ENAMETOOLONG;
            status = -1;
            break;
        }
        struct stat info;
        if (lstat(source, &info) < 0 || (heap ? !S_ISDIR(info.st_mode) : !S_ISCHR(info.st_mode)) ||
            mount(source, target, NULL, MS_BIND, NULL) < 0) {
            status = -1;
            break;
        }
    }
    int error = errno;
    closedir(nodes);
    if (status < 0)
        errno = error;
    return status;
}

static int start_stock_provider(const char *module)
{
    const char *const camera_module = "/vendor/lib64/hw/camera.xiaomi.so";
    const char *const provider = "/vendor/bin/hw/vendor.qti.camera.provider@2.7-service_64";
    /* Android camera init service groups for this Marble vendor image. */
    const gid_t groups[] = {1000, 1005, 1006, 1004, 1026, 2907};
    struct stat original;
    if (lstat(camera_module, &original) < 0 || !S_ISREG(original.st_mode) ||
        mount(module, camera_module, NULL, MS_BIND, NULL) < 0 ||
        mount(NULL, camera_module, NULL, MS_BIND | MS_REMOUNT | MS_RDONLY, NULL) < 0 ||
        setgroups(sizeof(groups) / sizeof(groups[0]), groups) < 0 ||
        setgid(1000) < 0 || setuid(1047) < 0) {
        perror("prepare stock camera provider");
        return 1;
    }

    execl(provider, provider, (char *)NULL);
    perror("exec stock camera provider");
    return 1;
}

static void capture_result(const camera3_callback_ops_t *ops, const camera3_capture_result_t *result)
{
    (void)ops;
    int event = atomic_load(&result_event);
    if (event < 0 || result->frame_number != atomic_load(&pending_frame) ||
        result->num_output_buffers != 1)
        return;
    atomic_store(&release_fence, result->output_buffers[0].release_fence);
    atomic_store(&result_status, result->output_buffers[0].status);
    eventfd_write(event, 1);
}

static void notification(const camera3_callback_ops_t *ops, const camera3_notify_msg_t *message)
{
    (void)ops;
    if (message->type == CAMERA3_MSG_SHUTTER &&
        message->message.shutter.frame_number == atomic_load(&pending_frame))
        atomic_store(&shutter_timestamp, message->message.shutter.timestamp);
    if (message->type == CAMERA3_MSG_ERROR)
        fprintf(stderr, "marble_android_camera3_notify|error=%d|frame=%u\n",
                message->message.error.error_code, message->message.error.frame_number);
}

static bool wait_ready(int fd, int timeout)
{
    struct pollfd event = {.fd = fd, .events = POLLIN};
    return poll(&event, 1, timeout) == 1 && (event.revents & POLLIN) &&
        !(event.revents & (POLLERR | POLLNVAL));
}

static int sync_dma(int fd, uint64_t flags)
{
    struct dma_buf_sync sync = {.flags = flags};
    return ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync);
}

static bool verify_bars(const uint8_t *pixels, size_t luma_size, uint32_t frame)
{
    unsigned int min_y = 255, max_y = 0, min_uv = 255, max_uv = 0;
    for (size_t i = 0; i < luma_size; i += 31) {
        if (pixels[i] < min_y)
            min_y = pixels[i];
        if (pixels[i] > max_y)
            max_y = pixels[i];
    }
    for (size_t i = luma_size; i < luma_size + luma_size / 2; i += 31) {
        if (pixels[i] < min_uv)
            min_uv = pixels[i];
        if (pixels[i] > max_uv)
            max_uv = pixels[i];
    }
    printf("marble_android_camera3_frame|frame=%u|shutter_ns=%" PRIuFAST64
           "|luma=%u..%u|chroma=%u..%u\n", frame, atomic_load(&shutter_timestamp),
           min_y, max_y, min_uv, max_uv);
    return max_y - min_y >= 40 && max_uv - min_uv >= 40;
}

struct jpeg_error {
    struct jpeg_error_mgr base;
    jmp_buf recovery;
};

static void jpeg_failure(j_common_ptr decoder)
{
    struct jpeg_error *error = (struct jpeg_error *)decoder->err;
    longjmp(error->recovery, 1);
}

static bool verify_jpeg(const uint8_t *pixels, size_t buffer_size,
                        unsigned int width, unsigned int height, uint32_t frame)
{
    struct camera3_jpeg_blob blob;
    memcpy(&blob, pixels + buffer_size - sizeof(blob), sizeof(blob));
    const size_t length = blob.jpeg_size;
    if (blob.jpeg_blob_id != CAMERA3_JPEG_BLOB_ID || length < 4 ||
        length > buffer_size - sizeof(blob) ||
        pixels[0] != 0xff || pixels[1] != 0xd8 ||
        pixels[length - 2] != 0xff || pixels[length - 1] != 0xd9)
        return false;

    struct jpeg_decompress_struct *decoder = calloc(1, sizeof(*decoder));
    if (!decoder)
        return false;
    struct jpeg_error error;
    decoder->err = jpeg_std_error(&error.base);
    error.base.error_exit = jpeg_failure;
    if (setjmp(error.recovery)) {
        jpeg_destroy_decompress(decoder);
        free(decoder);
        return false;
    }
    jpeg_create_decompress(decoder);
    jpeg_mem_src(decoder, pixels, length);
    bool valid = jpeg_read_header(decoder, TRUE) == JPEG_HEADER_OK &&
        decoder->image_width == width && decoder->image_height == height;
    unsigned int min_y = 255, max_y = 0, min_uv = 255, max_uv = 0;
    if (valid) {
        decoder->out_color_space = JCS_YCbCr;
        jpeg_start_decompress(decoder);
        JSAMPARRAY rows = (*decoder->mem->alloc_sarray)((j_common_ptr)decoder,
                                                       JPOOL_IMAGE, width * 3, 1);
        while (decoder->output_scanline < decoder->output_height) {
            if (jpeg_read_scanlines(decoder, rows, 1) != 1)
                break;
            for (unsigned int x = 0; x < width; x += 16) {
                unsigned int y = rows[0][3 * x];
                unsigned int cb = rows[0][3 * x + 1];
                if (y < min_y)
                    min_y = y;
                if (y > max_y)
                    max_y = y;
                if (cb < min_uv)
                    min_uv = cb;
                if (cb > max_uv)
                    max_uv = cb;
            }
        }
        valid = jpeg_finish_decompress(decoder) && decoder->err->num_warnings == 0;
    }
    jpeg_destroy_decompress(decoder);
    free(decoder);
    if (valid)
        printf("marble_android_camera3_jpeg|frame=%u|shutter_ns=%" PRIuFAST64
               "|bytes=%zu|size=%ux%u|luma=%u..%u|cb=%u..%u\n",
               frame, atomic_load(&shutter_timestamp), length, width, height,
               min_y, max_y, min_uv, max_uv);
    return valid && max_y - min_y >= 40 && max_uv - min_uv >= 40;
}

static int sensor_pattern(int sensor, int pattern)
{
    struct v4l2_control control = {.id = V4L2_CID_TEST_PATTERN, .value = pattern};
    if (ioctl(sensor, VIDIOC_S_CTRL, &control) < 0 ||
        ioctl(sensor, VIDIOC_G_CTRL, &control) < 0 || control.value != pattern)
        return -1;
    return 0;
}

static bool capture_bars(camera3_device_t *camera, const camera_metadata_t *settings,
                         int sensor, bool jpeg)
{
    enum { width = 1280, height = 720, max_frames = 9, required_frames = 3 };
    const size_t luma_size = width * height;
    const size_t buffer_size = jpeg ? luma_size : luma_size + luma_size / 2;
    camera3_stream_t stream = {
        .stream_type = CAMERA3_STREAM_OUTPUT,
        .width = width,
        .height = height,
        .format = jpeg ? HAL_PIXEL_FORMAT_BLOB : HAL_PIXEL_FORMAT_YCbCr_420_888,
        .data_space = HAL_DATASPACE_V0_JFIF,
        .rotation = CAMERA3_STREAM_ROTATION_0,
    };
    camera3_stream_t *streams[] = { &stream };
    camera3_stream_configuration_t config = {
        .num_streams = 1,
        .streams = streams,
        .operation_mode = CAMERA3_STREAM_CONFIGURATION_NORMAL_MODE,
    };

    int status = camera->ops->configure_streams(camera, &config);
    if (status || !stream.max_buffers) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=configure|status=%d\n", status);
        return false;
    }

    int heap = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
    struct dma_heap_allocation_data allocation = {.len = buffer_size, .fd_flags = O_RDWR | O_CLOEXEC};
    if (heap < 0 || ioctl(heap, DMA_HEAP_IOCTL_ALLOC, &allocation) < 0) {
        perror("allocate Camera3 DMA buffer");
        if (heap >= 0)
            close(heap);
        return false;
    }
    close(heap);

    int dma = (int)allocation.fd;
    uint8_t *pixels = mmap(NULL, buffer_size, PROT_READ | PROT_WRITE, MAP_SHARED, dma, 0);
    native_handle_t *handle = calloc(1, sizeof(*handle) + 2 * sizeof(int));
    int event = eventfd(0, EFD_CLOEXEC);
    bool success = false;
    unsigned int valid_frames = 0;
    if (pixels == MAP_FAILED || !handle || event < 0)
        goto release;
    /* CameraManager resets the sensor's existing test pattern on discovery. */
    if (sensor_pattern(sensor, 2) < 0) {
        perror("enable IMX355 colour bars");
        goto release;
    }
    puts("marble_android_camera3_sensor=ready|pattern=eight-vertical-colour-bars");
    atomic_store(&result_event, event);

    /* The HAL's generic buffer importer takes an fd for each plane. Both
     * planes of this linear allocation share the same DMA buffer.
     */
    handle->version = sizeof(*handle);
    handle->numFds = jpeg ? 1 : 2;
    handle->data[0] = dma;
    handle->data[1] = dma;
    buffer_handle_t buffer = handle;
    camera3_stream_buffer_t output = {
        .stream = &stream,
        .buffer = &buffer,
        .status = CAMERA3_BUFFER_STATUS_OK,
        .acquire_fence = -1,
        .release_fence = -1,
    };
    uint64_t previous_timestamp = 0;
    for (uint32_t frame = 1; frame <= max_frames && valid_frames < required_frames; ++frame) {
        if (sync_dma(dma, DMA_BUF_SYNC_START | DMA_BUF_SYNC_WRITE) < 0)
            goto flush;
        memset(pixels, 0x80, buffer_size);
        if (sync_dma(dma, DMA_BUF_SYNC_END | DMA_BUF_SYNC_WRITE) < 0)
            goto flush;

        atomic_store(&pending_frame, frame);
        atomic_store(&shutter_timestamp, 0);
        atomic_store(&result_status, CAMERA3_BUFFER_STATUS_ERROR);
        camera3_capture_request_t request = {
            .frame_number = frame,
            .settings = settings,
            .num_output_buffers = 1,
            .output_buffers = &output,
        };
        status = camera->ops->process_capture_request(camera, &request);
        eventfd_t result_count = 0;
        if (status || !wait_ready(event, 6000) ||
            eventfd_read(event, &result_count) < 0 || result_count != 1) {
            fprintf(stderr, "marble_android_camera3=blocked|stage=request|frame=%u|status=%d\n",
                    frame, status);
            goto flush;
        }

        int fence = atomic_exchange(&release_fence, -1);
        bool fence_ready = fence < 0 || wait_ready(fence, 1000);
        if (fence >= 0)
            close(fence);
        uint64_t timestamp = atomic_load(&shutter_timestamp);
        if (!fence_ready || timestamp <= previous_timestamp ||
            atomic_load(&result_status) != CAMERA3_BUFFER_STATUS_OK ||
            sync_dma(dma, DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ) < 0)
            goto flush;
        bool bars = jpeg ? verify_jpeg(pixels, buffer_size, width, height, frame) :
                          verify_bars(pixels, luma_size, frame);
        if (sync_dma(dma, DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ) < 0)
            goto flush;
        valid_frames += bars;
        previous_timestamp = timestamp;
    }
    success = valid_frames == required_frames;

flush:
    if (camera->ops->flush(camera) != 0)
        success = false;
    if (sensor_pattern(sensor, 0) < 0)
        success = false;
    int fence = atomic_exchange(&release_fence, -1);
    if (fence >= 0)
        close(fence);
release:
    atomic_store(&result_event, -1);
    if (event >= 0)
        close(event);
    free(handle);
    if (pixels != MAP_FAILED)
        munmap(pixels, buffer_size);
    close(dma);
    printf("marble_android_camera3_capture=%s|format=%s|size=%ux%u|verified_frames=%u|pattern=hardware-colour-bars\n",
           success ? "ready" : "blocked", jpeg ? "JPEG" : "NV12", width, height, valid_frames);
    return success;
}

int main(int argc, char **argv)
{
    if (argc != 5)
        return 2;
    const bool provider = strcmp(argv[4], "provider") == 0;
    const bool bars = strcmp(argv[3], "none") != 0;
    const bool jpeg = strcmp(argv[4], "jpeg") == 0;
    if (!provider && !jpeg && strcmp(argv[4], "nv12") != 0)
        return 2;

    if (unshare(CLONE_NEWNS) < 0 ||
        mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0 ||
        bind_camera_nodes(argv[2]) < 0) {
        perror("prepare Android camera devices");
        return 1;
    }
    if (provider)
        return start_stock_provider(argv[1]);
    if (setgroups(0, NULL) < 0 || setgid(1006) < 0 || setuid(1047) < 0) {
        perror("set Android camera credentials");
        return 1;
    }

    void *library = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=dlopen|error=%s\n", dlerror());
        return 1;
    }
    camera_module_t *module = dlsym(library, HAL_MODULE_INFO_SYM_AS_STR);
    if (!module || module->common.tag != HARDWARE_MODULE_TAG || !module->common.id ||
        strcmp(module->common.id, CAMERA_HARDWARE_MODULE_ID) != 0 ||
        !module->get_number_of_cameras || !module->get_camera_info || !module->common.methods ||
        !module->common.methods->open) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=module-interface\n");
        return 1;
    }
    if (module->init && module->init() != 0) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=module-init\n");
        return 1;
    }
    static const camera_module_callbacks_t module_callbacks = {
        .camera_device_status_change = camera_status,
        .torch_mode_status_change = torch_status
    };
    if (module->set_callbacks && module->set_callbacks(&module_callbacks) != 0)
        return 1;

    int devices = module->get_number_of_cameras();
    int id = devices > 0 ? 0 : atomic_load(&detected_camera);
    struct camera_info info;
    if (id < 0 || module->get_camera_info(id, &info) != 0 ||
        !info.static_camera_characteristics || info.device_version < CAMERA_DEVICE_API_VERSION_3_0) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=sensor-discovery|camera_count=%d|id=%d\n", devices, id);
        return 1;
    }
    printf("marble_android_camera3_devices=ready|internal=%d|id=%d|api=%#x|orientation=%d\n",
        devices, id, info.device_version, info.orientation);

    char identifier[16];
    snprintf(identifier, sizeof(identifier), "%d", id);
    struct hw_device_t *device = NULL;
    int status = module->common.methods->open(&module->common, identifier, &device);
    if (status != 0 || !device || !device->close) {
        fprintf(stderr, "marble_android_camera3=blocked|stage=open|status=%d\n", status);
        return 1;
    }

    static const camera3_callback_ops_t callbacks = {.process_capture_result = capture_result, .notify = notification};
    camera3_device_t *camera = (camera3_device_t *)device;
    const camera_metadata_t *settings = NULL;
    if (camera->ops && camera->ops->initialize &&
        camera->ops->construct_default_request_settings &&
        camera->ops->initialize(camera, &callbacks) == 0)
        settings = camera->ops->construct_default_request_settings(camera,
                       jpeg ? CAMERA3_TEMPLATE_STILL_CAPTURE : CAMERA3_TEMPLATE_PREVIEW);
    bool ready = settings != NULL;
    if (ready && bars) {
        int sensor = open(argv[3], O_RDWR | O_NOFOLLOW | O_CLOEXEC);
        ready = sensor >= 0 && camera->ops->configure_streams &&
            camera->ops->process_capture_request && camera->ops->flush &&
            capture_bars(camera, settings, sensor, jpeg);
        if (sensor >= 0)
            close(sensor);
    }
    if (device->close(device) != 0)
        ready = false;
    printf("marble_android_camera3=%s|scope=%s|id=%d\n", ready ? "ready" : "blocked",
           bars ? "physical-camera-colour-bars" : "physical-camera-open-preview-settings", id);
    return ready ? 0 : 1;
}
