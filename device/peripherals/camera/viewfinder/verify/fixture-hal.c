/* Test DSO used only in the QEMU Android root. Padded, pixel-strided planes
 * catch accidental memcpy of NV21, chroma swaps and padding leakage. */
#include <android/hardware_buffer.h>
#include <hardware/camera3.h>
#include <fcntl.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include "../camera-wire.h"


static unsigned buffers_live;
struct AHardwareBuffer {
    native_handle_t handle;
    int fd;
    unsigned stride, height;
    unsigned char data[];
};
int AHardwareBuffer_allocate(const AHardwareBuffer_Desc *d, AHardwareBuffer **out)
{
    if (getenv("FIXTURE_ALLOC_FAIL")) return -1;
    if (d->format != 35 || !(d->usage & GRALLOC_USAGE_HW_CAMERA_WRITE)) return -1;
    unsigned mode = 0;
    while (mode < MARBLE_MODE_COUNT && (d->width != marble_modes[mode].width ||
            d->height != marble_modes[mode].height)) ++mode;
    if (mode == MARBLE_MODE_COUNT) return -1;
    const unsigned stride = d->width + 32;
    *out = calloc(1, sizeof(**out) + (size_t)stride * d->height * 2);
    if (!*out) return -1;
    (*out)->fd = open("/dev/null", O_RDWR);
    if ((*out)->fd < 0) {
        free(*out);
        *out = NULL;
        return -1;
    }
    (*out)->handle.numFds = 1;
    (*out)->stride = stride;
    (*out)->height = d->height;
    ++buffers_live;
    return 0;
}
void AHardwareBuffer_release(AHardwareBuffer *b)
{
    close(b->fd);
    free(b);
    if (!--buffers_live)
        dprintf(2, "fixture_buffers_live=0|pid=%d\n", getpid());
}
const native_handle_t *AHardwareBuffer_getNativeHandle(const AHardwareBuffer *b) { return &b->handle; }
int AHardwareBuffer_lockPlanes(AHardwareBuffer *b, uint64_t usage, int32_t fence,
    const ARect *rect, AHardwareBuffer_Planes *p)
{
    (void)usage; (void)rect;
    if (fence != -1) return -1;
    size_t y_size = (size_t)b->stride * b->height;
    *p = (AHardwareBuffer_Planes){.planeCount = 3, .planes = {
        {b->data, 1, b->stride}, {b->data + y_size, 2, b->stride},
        {b->data + y_size * 3 / 2, 2, b->stride}}};
    return 0;
}
int AHardwareBuffer_unlock(AHardwareBuffer *b, int32_t *fence)
{
    (void)b; if (fence) *fence = -1; return 0;
}
static uint8_t version = ANDROID_INFO_SUPPORTED_BUFFER_MANAGEMENT_VERSION_HIDL_DEVICE_3_5;
static int32_t partials = 2;
static int dummy;
static const camera_metadata_t *meta = (const camera_metadata_t *)&dummy;
size_t get_camera_metadata_entry_count(const camera_metadata_t *m) { return m == meta; }
int find_camera_metadata_ro_entry(const camera_metadata_t *m, uint32_t tag, camera_metadata_ro_entry_t *e)
{
    if (m != meta) return -1;
    e->count = 1;
    if (tag == ANDROID_INFO_SUPPORTED_BUFFER_MANAGEMENT_VERSION && !getenv("FIXTURE_UNMANAGED")) {
        e->data.u8 = &version; return 0;
    }
    if (tag == ANDROID_SCALER_AVAILABLE_STREAM_CONFIGURATIONS && !getenv("FIXTURE_VGA_ONLY")) {
#define MODE(w,h) 35, w, h, ANDROID_SCALER_AVAILABLE_STREAM_CONFIGURATIONS_OUTPUT,
        static const int32_t modes[] = { MARBLE_MODES(MODE) };
#undef MODE
        e->count = sizeof(modes) / sizeof(modes[0]);
        e->data.i32 = modes;
        return 0;
    }
    if (tag == ANDROID_REQUEST_PARTIAL_RESULT_COUNT) { e->data.i32 = &partials; return 0; }
    return -1;
}
static const camera3_callback_ops_t *cb;
static char active_id;
static unsigned frames;
static uint64_t shutter_ns;
static int flushed;
static int initialize(const camera3_device_t *d, const camera3_callback_ops_t *c) { (void)d; cb=c; return 0; }
static int configure(const camera3_device_t *d, camera3_stream_configuration_t *cfg)
{
    (void)d;
    if (!cfg->streams[0]->physical_camera_id || *cfg->streams[0]->physical_camera_id) return -1;
    dprintf(2, "fixture_stream=%ux%u\n", cfg->streams[0]->width, cfg->streams[0]->height);
    cfg->streams[0]->max_buffers = 2; return 0;
}
static const camera_metadata_t *settings(const camera3_device_t *d, int type)
{ (void)d; return type == CAMERA3_TEMPLATE_PREVIEW ? meta : NULL; }
static int capture(const camera3_device_t *d, camera3_capture_request_t *r)
{
    (void)d;
    if (!active_id || flushed || r->frame_number != frames + 1) return -1;
    ++frames;
    if (r->settings != meta || r->num_output_buffers != 1) return -1;
    camera3_stream_buffer_t buf = r->output_buffers[0];
    if (!buf.buffer || buf.acquire_fence != -1) return -1;
    if (!*buf.buffer) {
        if (getenv("FIXTURE_UNMANAGED")) return -1;
        camera3_buffer_request_t req = {.stream=buf.stream, .num_buffers_requested=1};
        camera3_stream_buffer_ret_t ret = {.output_buffers=&buf};
        uint32_t n;
        if (cb->request_stream_buffers(cb, 1, &req, &n, &ret) != CAMERA3_BUF_REQ_OK || n != 1) return -1;
    }
    AHardwareBuffer *b = (AHardwareBuffer *)*buf.buffer;
    int y = 32 + r->frame_number % 160, cb_value = 90, cr = 170;
    if (access("/render-scene", F_OK) == 0) {
        y = 110 + r->frame_number % 20;
        if (active_id == '0') { cb_value = 80; cr = 210; }
        else { cb_value = 210; cr = 80; }
    }
    size_t y_size = (size_t)b->stride * b->height;
    memset(b->data, y, y_size);
    memset(b->data + y_size, cb_value, y_size / 2);
    memset(b->data + y_size * 3 / 2, cr, y_size / 2);
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    uint64_t current = (uint64_t)now.tv_sec * 1000000000 + now.tv_nsec;
    if (shutter_ns && current < shutter_ns + 33333333)
        usleep((shutter_ns + 33333333 - current) / 1000);
    clock_gettime(CLOCK_MONOTONIC, &now);
    shutter_ns = (uint64_t)now.tv_sec * 1000000000 + now.tv_nsec;
    camera3_notify_msg_t shutter = {.type=CAMERA3_MSG_SHUTTER, .message.shutter={r->frame_number, shutter_ns}};
    cb->notify(cb,&shutter);
    camera3_capture_result_t result = {.frame_number=r->frame_number, .result=meta, .partial_result=1,
        .num_output_buffers=1, .output_buffers=&buf};
    int fence[2];
    if (pipe(fence)) return -1;
    if (!getenv("FIXTURE_BAD_FENCE") && write(fence[1], "1", 1) != 1) return -1;
    close(fence[1]);
    buf.release_fence = fence[0];
    cb->process_capture_result(cb, &result);
    result.num_output_buffers=0;
    result.partial_result=2;
    cb->process_capture_result(cb, &result);
    /* Allow TCG and the software Vulkan device to draw between supplied frames. */
    if (access("/render-test", F_OK) == 0) usleep(750000);
    return 0;
}
static int flush(const camera3_device_t *d)
{
    (void)d;
    if (!active_id || flushed) return -1;
    flushed = 1;
    dprintf(2, "fixture_device=flush|id=%c|pid=%d|frames=%u\n", active_id, getpid(), frames);
    return 0;
}
static int close_device(hw_device_t *d)
{
    (void)d;
    if (!active_id || (frames && !flushed)) return -1;
    dprintf(2, "fixture_device=close|id=%c|pid=%d|frames=%u\n", active_id, getpid(), frames);
    active_id = 0;
    return 0;
}
static camera3_device_ops_t ops = {.initialize=initialize, .configure_streams=configure,
    .construct_default_request_settings=settings, .process_capture_request=capture, .flush=flush};
static camera3_device_t device = {.common.close=close_device, .ops=&ops};
static int open_device(const hw_module_t *m, const char *id, hw_device_t **out)
{
    (void)m;
    if (active_id || buffers_live || (*id != '0' && *id != '1')) return -1;
    active_id = *id;
    frames = 0;
    shutter_ns = 0;
    flushed = 0;
    dprintf(2, "fixture_device=open|id=%c|pid=%d\n", active_id, getpid());
    *out = &device.common;
    return 0;
}
static int init_module(void)
{
    if (access("/cold-start", F_OK) == 0) {
        dprintf(2, "fixture_cold_start=begin|delay_seconds=10\n");
        sleep(10);
        dprintf(2, "fixture_cold_start=end\n");
    }
    return 0;
}
static hw_module_methods_t methods = {.open=open_device};
static int count(void) { return 2; }
static int info(int id, camera_info_t *i) { (void)id; i->static_camera_characteristics=meta; return 0; }
camera_module_t HAL_MODULE_INFO_SYM = {.common.methods=&methods,.get_number_of_cameras=count,
    .get_camera_info=info,.init=init_module};
