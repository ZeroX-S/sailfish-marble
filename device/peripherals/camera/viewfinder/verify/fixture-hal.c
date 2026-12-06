/* QEMU-only Camera3 HAL with controllable plane layout and delayed metadata. */
#include <android/hardware_buffer.h>
#include <hardware/camera3.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include "../camera-wire.h"


enum { PIPELINE_DEPTH = 4 };
enum uv_order { PLANAR, NV12, NV21 };
static unsigned buffers_live;
struct AHardwareBuffer {
    native_handle_t handle;
    int fd;
    unsigned stride, width, height;
    enum uv_order order;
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
    (*out)->width = d->width;
    (*out)->height = d->height;
    const char *order = getenv("FIXTURE_UV");
    (*out)->order = order && !strcmp(order, "planar") ? PLANAR
        : order && !strcmp(order, "nv12") ? NV12 : NV21;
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
    unsigned char *chroma = b->data + y_size;
    *p = (AHardwareBuffer_Planes){.planeCount = 3, .planes = {
        {b->data, 1, b->stride}, {chroma + (b->order == NV21), 2, b->stride},
        {chroma + (b->order == PLANAR ? y_size / 2 : b->order == NV12), 2, b->stride}}};
    return 0;
}
int AHardwareBuffer_unlock(AHardwareBuffer *b, int32_t *fence)
{
    (void)b; if (fence) *fence = -1; return 0;
}
static const uint8_t version = ANDROID_INFO_SUPPORTED_BUFFER_MANAGEMENT_VERSION_HIDL_DEVICE_3_5;
static const int32_t partials = 2;
/* Deliberately nonzero sensor origin. Requests use active-array coordinates. */
static const int32_t active_array[] = {12, 8, 4000, 3000};

/* Only the metadata API used by the probe is needed in this test DSO. */
struct camera_metadata {
    unsigned camera;
    int32_t fps[2];
    int32_t crop[4];
    uint8_t ois;
    bool has_ois, has_crop;
    size_t capacity;
};
static const camera_metadata_t rear = {.camera = 0}, front = {.camera = 1};
static const camera_metadata_t preview = {.fps = {15, 30}, .capacity = 1};
size_t get_camera_metadata_entry_count(const camera_metadata_t *m) { return 1 + m->has_ois + m->has_crop; }
size_t get_camera_metadata_data_count(const camera_metadata_t *m)
{
    return sizeof(m->fps) + (m->has_crop ? sizeof(m->crop) : 0);
}

camera_metadata_t *clone_camera_metadata(const camera_metadata_t *m)
{
    camera_metadata_t *copy = malloc(sizeof(*copy));
    if (copy) *copy = *m;
    return copy;
}

camera_metadata_t *allocate_camera_metadata(size_t entries, size_t data)
{
    if (data < sizeof(preview.fps)) return NULL;
    camera_metadata_t *m = calloc(1, sizeof(*m));
    if (m) m->capacity = entries;
    return m;
}

void free_camera_metadata(camera_metadata_t *m) { free(m); }

int append_camera_metadata(camera_metadata_t *to, const camera_metadata_t *from)
{
    size_t capacity = to->capacity;
    if (capacity < get_camera_metadata_entry_count(from)) return -1;
    *to = *from;
    to->capacity = capacity;
    return 0;
}

int find_camera_metadata_entry(camera_metadata_t *m, uint32_t tag, camera_metadata_entry_t *e)
{
    if (tag == ANDROID_CONTROL_AE_TARGET_FPS_RANGE) {
        *e = (camera_metadata_entry_t){.index = 0, .count = 2, .data.i32 = m->fps};
        return 0;
    }
    if (tag == ANDROID_LENS_OPTICAL_STABILIZATION_MODE && m->has_ois) {
        *e = (camera_metadata_entry_t){.index = 1, .count = 1, .data.u8 = &m->ois};
        return 0;
    }
    if (tag == ANDROID_SCALER_CROP_REGION && m->has_crop) {
        *e = (camera_metadata_entry_t){.index = 2, .count = 4, .data.i32 = m->crop};
        return 0;
    }
    return -1;
}

int update_camera_metadata_entry(camera_metadata_t *m, size_t index, const void *data, size_t count,
    camera_metadata_entry_t *updated)
{
    if (updated) return -1;
    if (index == 0 && count == 2) memcpy(m->fps, data, sizeof(m->fps));
    else if (index == 2 && count == 4) memcpy(m->crop, data, sizeof(m->crop));
    else return -1;
    return 0;
}

int add_camera_metadata_entry(camera_metadata_t *m, uint32_t tag, const void *data, size_t count)
{
    if (m->capacity <= get_camera_metadata_entry_count(m)) return -1;
    if (tag == ANDROID_LENS_OPTICAL_STABILIZATION_MODE && count == 1 && !m->has_ois) {
        m->has_ois = true;
        m->ois = *(const uint8_t *)data;
    } else if (tag == ANDROID_SCALER_CROP_REGION && count == 4 && !m->has_crop) {
        m->has_crop = true;
        memcpy(m->crop, data, sizeof(m->crop));
    } else {
        return -1;
    }
    return 0;
}

int find_camera_metadata_ro_entry(const camera_metadata_t *m, uint32_t tag, camera_metadata_ro_entry_t *e)
{
    if (m != &rear && m != &front) {
        camera_metadata_entry_t writable;
        if (find_camera_metadata_entry((camera_metadata_t *)m, tag, &writable)) return -1;
        *e = (camera_metadata_ro_entry_t){.index = writable.index, .count = writable.count,
            .data.u8 = writable.data.u8};
        return 0;
    }
    e->count = 1;
    if (tag == ANDROID_SENSOR_INFO_ACTIVE_ARRAY_SIZE) {
        e->count = 4;
        e->data.i32 = active_array;
        return 0;
    }
    if (tag == ANDROID_SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) {
        static const float limit[] = {8.0f, 4.0f};
        e->data.f = &limit[m->camera];
        return 0;
    }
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
    if (tag == ANDROID_CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES) {
        static const int32_t fps[] = {15, 30, 24, 30, 30, 30};
        e->count = sizeof(fps) / sizeof(fps[0]);
        e->data.i32 = fps;
        return 0;
    }
    if (tag == ANDROID_LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION) {
        static const uint8_t ois[] = {0, 1};
        e->count = m->camera ? 1 : 2;
        e->data.u8 = ois;
        return 0;
    }
    return -1;
}

static const camera3_callback_ops_t *cb;
static char active_id;
static unsigned frames, completed, peak, head, queued;
static bool flushed, worker_live, daemon_mode, managed, scene, slow_render;
static pthread_t worker;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t event = PTHREAD_COND_INITIALIZER;
static struct pending {
    unsigned number;
    camera3_stream_buffer_t buffer;
    const camera_metadata_t *settings;
    int32_t crop[4];
} requests[PIPELINE_DEPTH];

static int configure(const camera3_device_t *d, camera3_stream_configuration_t *cfg)
{
    (void)d;
    if (!cfg->streams[0]->physical_camera_id || *cfg->streams[0]->physical_camera_id) return -1;
    dprintf(2, "fixture_stream=%ux%u\n", cfg->streams[0]->width, cfg->streams[0]->height);
    cfg->streams[0]->max_buffers = PIPELINE_DEPTH + 1;
    return 0;
}

static const camera_metadata_t *settings(const camera3_device_t *d, int type)
{
    (void)d;
    return type == CAMERA3_TEMPLATE_PREVIEW ? &preview : NULL;
}

static void chroma_rows(AHardwareBuffer *buffer, unsigned row, unsigned char **u, unsigned char **v)
{
    size_t y_size = (size_t)buffer->stride * buffer->height;
    *u = buffer->data + y_size + row * buffer->stride + (buffer->order == NV21);
    *v = buffer->data + y_size + row * buffer->stride + (buffer->order == PLANAR ? y_size / 2 : buffer->order == NV12);
}

static unsigned project_edge(int position, int start, int extent, unsigned pixels)
{
    int delta = position - start;
    if (delta <= 0) return 0;
    if (delta >= extent) return pixels;
    return ((delta * pixels + extent - 1) / extent + 1) & ~1u;
}

static void draw_quadrants(AHardwareBuffer *buffer, const int32_t crop[4])
{
    /* BT.601 limited range. A cyan patch inside the red quadrant measures
     * both scale and position as the requested sensor crop fills the frame. */
    static const unsigned char yuv[4][3] = {{81, 90, 240}, {145, 54, 34},
        {41, 240, 110}, {210, 16, 146}};
    const unsigned char marker[] = {170, 166, 16};
    const unsigned stride = buffer->stride;
    const unsigned middle_x = project_edge(2000, crop[0], crop[2], buffer->width);
    const unsigned middle_y = project_edge(1500, crop[1], crop[3], buffer->height);
    const unsigned left = project_edge(1810, crop[0], crop[2], buffer->width);
    const unsigned right = project_edge(1940, crop[0], crop[2], buffer->width);
    const unsigned top = project_edge(1350, crop[1], crop[3], buffer->height);
    const unsigned bottom = project_edge(1455, crop[1], crop[3], buffer->height);
    for (unsigned row = 0; row < buffer->height; ++row) {
        const unsigned index = row < middle_y ? 0 : 2;
        const bool marked = row >= top && row < bottom;
        unsigned char *y = buffer->data + row * stride;
        memset(y, yuv[index][0], middle_x);
        memset(y + middle_x, yuv[index + 1][0], buffer->width - middle_x);
        if (marked) memset(y + left, marker[0], right - left);
        if (row % 2) continue;
        unsigned char *u, *v;
        chroma_rows(buffer, row / 2, &u, &v);
        for (unsigned col = 0; col < buffer->width; col += 2) {
            const unsigned char *sample = marked && col >= left && col < right
                ? marker : yuv[index + (col >= middle_x)];
            u[col] = sample[1];
            v[col] = sample[2];
        }
    }
}

static void check_settings(const struct pending *request)
{
    const camera_metadata_t *settings = request->settings;
    if (!settings->has_crop || memcmp(settings->crop, request->crop, sizeof(request->crop))) {
        dprintf(2, "fixture_crop_settings=invalid|frame=%u\n", request->number);
        abort();
    }
}

static void complete_metadata(const struct pending *request)
{
    check_settings(request);
    camera3_capture_result_t result = {.frame_number = request->number, .result = &preview, .partial_result = 2};
    cb->process_capture_result(cb, &result);
}

static bool complete_buffer(struct pending request, uint64_t timestamp)
{
    camera3_stream_buffer_t buf = request.buffer;
    AHardwareBuffer *buffer = (AHardwareBuffer *)*buf.buffer;
    if (scene) {
        draw_quadrants(buffer, request.crop);
        buffer->data[0] = 32 + request.number % 160;
    } else {
        memset(buffer->data, 32 + request.number % 160, (size_t)buffer->stride * buffer->height);
        for (unsigned row = 0; row < buffer->height / 2; ++row) {
            unsigned char *u, *v;
            chroma_rows(buffer, row, &u, &v);
            for (unsigned col = 0; col < buffer->width; col += 2) {
                u[col] = 90;
                v[col] = 170;
            }
        }
    }
    int fence[2];
    if (pipe(fence)) return false;
    bool ok = getenv("FIXTURE_BAD_FENCE") || write(fence[1], "1", 1) == 1;
    close(fence[1]);
    buf.release_fence = fence[0];
    camera3_notify_msg_t shutter = {.type = CAMERA3_MSG_SHUTTER, .message.shutter = {request.number, timestamp}};
    cb->notify(cb, &shutter);
    camera3_capture_result_t result = {.frame_number = request.number, .result = &preview, .partial_result = 1,
        .num_output_buffers = 1, .output_buffers = &buf};
    cb->process_capture_result(cb, &result);
    return ok;
}

static void *complete_requests(void *unused)
{
    (void)unused;
    struct pending metadata_due = {0};
    struct timespec next = {0};
    const unsigned initial_depth = daemon_mode && managed ? PIPELINE_DEPTH : 1;
    for (;;) {
        pthread_mutex_lock(&lock);
        while (!flushed && queued < (completed ? 1u : initial_depth))
            pthread_cond_wait(&event, &lock);
        if (flushed) {
            pthread_mutex_unlock(&lock);
            break;
        }
        struct pending request = requests[head];
        head = (head + 1) % PIPELINE_DEPTH;
        --queued;
        pthread_mutex_unlock(&lock);

        if (completed)
            clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL);
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        uint64_t timestamp = (uint64_t)now.tv_sec * 1000000000 + now.tv_nsec;
        next = now;
        next.tv_nsec += slow_render ? 750000000 : 33333333;
        if (next.tv_nsec >= 1000000000) {
            ++next.tv_sec;
            next.tv_nsec -= 1000000000;
        }
        check_settings(&request);
        if (!complete_buffer(request, timestamp)) {
            camera3_notify_msg_t error = {.type = CAMERA3_MSG_ERROR,
                .message.error = {.frame_number = request.number, .error_code = CAMERA3_MSG_ERROR_DEVICE}};
            cb->notify(cb, &error);
        }
        if (daemon_mode) {
            if (metadata_due.number) complete_metadata(&metadata_due);
            metadata_due = request;
        } else {
            complete_metadata(&request);
        }
        ++completed;
    }
    if (metadata_due.number) complete_metadata(&metadata_due);
    return NULL;
}

static int initialize(const camera3_device_t *d, const camera3_callback_ops_t *callbacks)
{
    (void)d;
    cb = callbacks;
    int rc = pthread_create(&worker, NULL, complete_requests, NULL);
    worker_live = rc == 0;
    return rc;
}

static int capture(const camera3_device_t *d, camera3_capture_request_t *r)
{
    (void)d;
    const camera_metadata_t *m = r->settings;
    if (!active_id || flushed || r->frame_number != frames + 1 || !m ||
            m->fps[0] != 24 || m->fps[1] != 30 ||
            (active_id == '0' && (!m->has_ois || m->ois != 1)) ||
            (active_id == '1' && m->has_ois) || r->num_output_buffers != 1 || !m->has_crop)
        return -1;
    const int32_t *crop = m->crop;
    if (crop[0] < 0 || crop[1] < 0 || crop[2] < 2 || crop[3] < 2 ||
            (crop[2] & 1) || (crop[3] & 1) ||
            crop[0] > active_array[2] - crop[2] || crop[1] > active_array[3] - crop[3])
        return -1;
    camera3_stream_buffer_t buf = r->output_buffers[0];
    if (!buf.buffer || buf.acquire_fence != -1) return -1;
    if (!*buf.buffer) {
        if (!managed) return -1;
        camera3_buffer_request_t req = {.stream = buf.stream, .num_buffers_requested = 1};
        camera3_stream_buffer_ret_t ret = {.output_buffers = &buf};
        uint32_t n;
        if (cb->request_stream_buffers(cb, 1, &req, &n, &ret) != CAMERA3_BUF_REQ_OK || n != 1) return -1;
    }

    pthread_mutex_lock(&lock);
    if (queued >= PIPELINE_DEPTH) {
        pthread_mutex_unlock(&lock);
        return -1;
    }
    struct pending *request = &requests[(head + queued) % PIPELINE_DEPTH];
    *request = (struct pending){.number = r->frame_number, .buffer = buf, .settings = m};
    memcpy(request->crop, crop, sizeof(request->crop));
    if (++queued > peak) peak = queued;
    ++frames;
    if (queued == PIPELINE_DEPTH && frames == PIPELINE_DEPTH)
        dprintf(2, "fixture_pipeline=primed|id=%c|queued=%u\n", active_id, queued);
    pthread_cond_signal(&event);
    pthread_mutex_unlock(&lock);
    return 0;
}

static int flush(const camera3_device_t *d)
{
    (void)d;
    if (!active_id || flushed) return -1;
    pthread_mutex_lock(&lock);
    flushed = true;
    pthread_cond_signal(&event);
    pthread_mutex_unlock(&lock);
    if (worker_live) {
        pthread_join(worker, NULL);
        worker_live = false;
    }
    while (queued) {
        struct pending *request = &requests[head];
        check_settings(request);
        camera3_notify_msg_t error = {.type = CAMERA3_MSG_ERROR, .message.error = {
            .frame_number = request->number, .error_code = CAMERA3_MSG_ERROR_REQUEST}};
        cb->notify(cb, &error);
        request->buffer.status = CAMERA3_BUFFER_STATUS_ERROR;
        camera3_capture_result_t result = {.frame_number = request->number,
            .num_output_buffers = 1, .output_buffers = &request->buffer};
        cb->process_capture_result(cb, &result);
        head = (head + 1) % PIPELINE_DEPTH;
        --queued;
    }
    dprintf(2, "fixture_device=flush|id=%c|pid=%d|frames=%u|completed=%u|peak=%u\n",
        active_id, getpid(), frames, completed, peak);
    return 0;
}

static int close_device(hw_device_t *d)
{
    (void)d;
    if (!active_id || (frames && !flushed)) return -1;
    if (worker_live) flush(NULL);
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
    frames = completed = head = queued = peak = 0;
    flushed = worker_live = false;
    daemon_mode = getenv("MARBLE_CAMERA_DAEMON") != NULL;
    managed = getenv("FIXTURE_UNMANAGED") == NULL;
    scene = access("/render-scene", F_OK) == 0;
    slow_render = access("/render-test", F_OK) == 0;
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
static int info(int id, camera_info_t *i)
{
    if (id != 0 && id != 1) return -1;
    i->facing = id ? CAMERA_FACING_FRONT : CAMERA_FACING_BACK;
    i->orientation = id ? 270 : 90;
    i->static_camera_characteristics = id ? &front : &rear;
    return 0;
}
camera_module_t HAL_MODULE_INFO_SYM = {.common.methods=&methods,.get_number_of_cameras=count,
    .get_camera_info=info,.init=init_module};
