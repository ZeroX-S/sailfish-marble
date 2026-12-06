#define _GNU_SOURCE
#include <gst/base/gstpushsrc.h>
#include <gst/video/video.h>
#include <gst/video/video-converter.h>
#define GST_USE_UNSTABLE_API
#include <gst/basecamerabinsrc/gstbasecamerasrc.h>
#include <gst/interfaces/photography.h>
#include "camera-wire.h"
#include <errno.h>
#include <fcntl.h>
#include <dlfcn.h>
#include <droidmediacodec.h>
#include <poll.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#define PACKAGE "marble-camera"
GST_DEBUG_CATEGORY_STATIC(marble_camera_debug);
#define GST_CAT_DEFAULT marble_camera_debug
#define FIRST_FRAME_TIMEOUT (25 * G_TIME_SPAN_SECOND)
#define FRAME_TIMEOUT (6 * G_TIME_SPAN_SECOND)
#define CAMERA_SOCKET "/usr/share/jolla-camera/marble.sock"

typedef struct {
    void *base;
    gsize total_size, slot_stride;
    int notify_fd;
    gint refcount;
    GMutex lock;
    guint released, held;
} MarbleShmRing;

typedef struct {
    MarbleShmRing *ring;
    guint slot;
} MarbleShmFrame;

typedef struct {
    GstPushSrc parent;
    gchar *device;
    int fd;
    MarbleShmRing *ring;
    gboolean try_shm;
    char session_id;
    guint session_frames;
    gint64 first_frame, last_frame;
    gboolean flushing;
    gint64 first_deadline;
    guint8 *pending;
    gsize received;
    guint frames;
    int mode;
    gboolean awaiting_mode;
    gboolean zoom_handshake, zoom_ready;
    guint zoom_x100, sent_zoom_x100, zoom_limit_bytes;
    guint8 zoom_limit_wire[4];
    gfloat max_zoom;
    gboolean awaiting_tag;
    gboolean request_flash, request_torch;
    gboolean flashed;
    gint64 flash_due, torch_due;
    GstVideoInfo input, output;
    GstVideoConverter *converter;
    GstClockTime last_pts;
} MarbleSrc;
typedef GstPushSrcClass MarbleSrcClass;
G_DEFINE_TYPE(MarbleSrc, marble_src, GST_TYPE_PUSH_SRC)

enum { PROP_DEVICE = 1, PROP_MAX_ZOOM };
#define RAW_MODE(w,h) "video/x-raw,format=NV12,width=" #w ",height=" #h \
    ",framerate=(fraction){30/1,0/1},pixel-aspect-ratio=1/1"
static GstStaticPadTemplate pad = GST_STATIC_PAD_TEMPLATE("src", GST_PAD_SRC, GST_PAD_ALWAYS,
    GST_STATIC_CAPS(RAW_MODE(640,480) ";" RAW_MODE(1280,960) ";" RAW_MODE(1280,720) ";"
                    RAW_MODE(1920,1080) ";" RAW_MODE(1920,1440)));

static void set_device(GObject *obj, guint id, const GValue *value, GParamSpec *spec)
{
    MarbleSrc *src = (MarbleSrc *)obj;
    if (id != PROP_DEVICE) { G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec); return; }
    GST_OBJECT_LOCK(src);
    gboolean changed = g_strcmp0(src->device, g_value_get_string(value)) != 0;
    if (changed) {
        g_free(src->device);
        src->device = g_value_dup_string(value);
        src->zoom_ready = FALSE;
        src->zoom_x100 = MARBLE_ZOOM_1X;
        src->max_zoom = 1.0f;
    }
    GST_OBJECT_UNLOCK(src);
    if (changed) g_object_notify(obj, "max-zoom");
}
static void get_device(GObject *obj, guint id, GValue *value, GParamSpec *spec)
{
    MarbleSrc *src = (MarbleSrc *)obj;
    GST_OBJECT_LOCK(src);
    if (id == PROP_DEVICE) g_value_set_string(value, src->device);
    else if (id == PROP_MAX_ZOOM) g_value_set_float(value, src->max_zoom);
    else G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec);
    GST_OBJECT_UNLOCK(src);
}

/* Called with the source lock held. */
static char src_device_id(MarbleSrc *src)
{
    if (!g_strcmp0(src->device, "0")) return '0';
    if (!g_strcmp0(src->device, "1")) return '1';
    return 0;
}

static int open_camera(char id, int mode, gboolean shm, gboolean zoom_handshake, guint zoom)
{
    const struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = CAMERA_SOCKET};
    if (!id) return -1;
    const guint8 request[] = {
        zoom_handshake ? (shm ? 's' : 'm') : (shm ? 'S' : 'M'),
        id, 'a' + mode, MARBLE_ZOOM_COMMAND(zoom),
    };
    const gsize bytes = zoom_handshake ? sizeof(request) : 3;
    /* Normally a pending switch connects immediately to the listener backlog. */
    for (unsigned attempt = 0; attempt < 5; ++attempt) {
        int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        if (fd < 0) break;
        if (connect(fd, (const struct sockaddr *)&addr, sizeof(addr)) == 0) {
            ssize_t written;
            do written = send(fd, request, bytes, MSG_NOSIGNAL); while (written < 0 && errno == EINTR);
            if (written == (ssize_t)bytes) return fd;
            close(fd);
            break;
        }
        int error = errno;
        close(fd);
        if (error != EAGAIN && error != ECONNREFUSED && error != ENOENT && error != EINTR) break;
        if (attempt < 4) g_usleep(60000);
    }
    return -1;
}

static void ring_unref(MarbleShmRing *ring)
{
    if (!g_atomic_int_dec_and_test(&ring->refcount)) return;
    if (ring->notify_fd >= 0) close(ring->notify_fd);
    munmap(ring->base, ring->total_size);
    g_mutex_clear(&ring->lock);
    g_free(ring);
}

static MarbleShmRing *ring_map(int fd, int camera, gsize frame_size)
{
    const gsize stride = marble_slot_stride(frame_size, getpagesize());
    const gsize size = stride * MARBLE_SHM_SLOTS;
    const int required = F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL;
    int seals = fcntl(fd, F_GET_SEALS);
    struct stat stat;
    if (seals < 0 || (seals & required) != required || fstat(fd, &stat) ||
            !S_ISREG(stat.st_mode) || stat.st_size != (off_t)size) return NULL;
    int notify = fcntl(camera, F_DUPFD_CLOEXEC, 0);
    if (notify < 0) return NULL;
    void *base = mmap(NULL, size, PROT_READ, MAP_SHARED, fd, 0);
    if (base == MAP_FAILED) {
        close(notify);
        return NULL;
    }
    MarbleShmRing *ring = g_new0(MarbleShmRing, 1);
    ring->base = base;
    ring->slot_stride = stride;
    ring->total_size = size;
    ring->notify_fd = notify;
    ring->refcount = 1;
    g_mutex_init(&ring->lock);
    return ring;
}

/* Called with the ring lock held. A full socket leaves acks queued for create(). */
static void ring_notify(MarbleShmRing *ring)
{
    while (ring->notify_fd >= 0 && ring->released) {
        guint slot = __builtin_ctz(ring->released);
        const char ack = '0' + slot;
        ssize_t n = send(ring->notify_fd, &ack, 1, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return;
        if (n != 1) {
            shutdown(ring->notify_fd, SHUT_RDWR);
            return;
        }
        ring->released &= ~(1u << slot);
    }
}

static void release_slot(gpointer data)
{
    MarbleShmFrame *frame = data;
    MarbleShmRing *ring = frame->ring;
    g_mutex_lock(&ring->lock);
    ring->held &= ~(1u << frame->slot);
    ring->released |= 1u << frame->slot;
    ring_notify(ring);
    g_mutex_unlock(&ring->lock);
    ring_unref(ring);
    g_free(frame);
}

static GstBuffer *wrap_slot(MarbleShmRing *ring, guint slot, gsize size)
{
    if (slot >= MARBLE_SHM_SLOTS) return NULL;
    const guint bit = 1u << slot;
    g_mutex_lock(&ring->lock);
    gboolean available = !((ring->held | ring->released) & bit);
    if (available) ring->held |= bit;
    g_mutex_unlock(&ring->lock);
    if (!available) return NULL;
    MarbleShmFrame *frame = g_new(MarbleShmFrame, 1);
    *frame = (MarbleShmFrame){ring, slot};
    g_atomic_int_inc(&ring->refcount);
    GstBuffer *buffer = gst_buffer_new();
    gst_buffer_append_memory(buffer, gst_memory_new_wrapped(GST_MEMORY_FLAG_READONLY,
        (guint8 *)ring->base + slot * ring->slot_stride, size, 0, size, frame, release_slot));
    return buffer;
}

static ssize_t read_mode(int fd, char *reply, int *shared)
{
    struct iovec body = {.iov_base = reply, .iov_len = 1};
    union {
        struct cmsghdr align;
        char bytes[CMSG_SPACE(sizeof(int))];
    } ancillary;
    struct msghdr msg = {
        .msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    ssize_t n = recvmsg(fd, &msg, MSG_CMSG_CLOEXEC);
    if (n <= 0) return n;
    for (struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg); cmsg; cmsg = CMSG_NXTHDR(&msg, cmsg)) {
        if (cmsg->cmsg_level != SOL_SOCKET || cmsg->cmsg_type != SCM_RIGHTS) continue;
        const unsigned count = (cmsg->cmsg_len - CMSG_LEN(0)) / sizeof(int);
        for (unsigned i = 0; i < count; ++i) {
            int descriptor;
            memcpy(&descriptor, CMSG_DATA(cmsg) + i * sizeof(int), sizeof(descriptor));
            if (*shared < 0 && count == 1 && !(msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC)))
                *shared = descriptor;
            else
                close(descriptor);
        }
    }
    return n;
}

static void source_metrics(MarbleSrc *src, const char *step)
{
    gint64 elapsed = src->last_frame - src->first_frame;
    GST_INFO_OBJECT(src, "marble_camera_src_step=%s|id=%c|pid=%d|frames=%u|ms=%lld|fps=%.1f|transport=%s",
        step, src->session_id, getpid(), src->session_frames, (long long)(elapsed / 1000),
        elapsed > 0 ? (src->session_frames - 1) * 1000000.0 / elapsed : 0.0,
        src->ring ? "shm" : "socket");
}

static void close_camera(MarbleSrc *src)
{
    if (src->session_frames) source_metrics(src, "closed");
    src->session_frames = 0;
    src->zoom_ready = FALSE;
    src->zoom_limit_bytes = 0;
    if (src->ring) {
        g_mutex_lock(&src->ring->lock);
        close(src->ring->notify_fd);
        src->ring->notify_fd = -1;
        g_mutex_unlock(&src->ring->lock);
        g_clear_pointer(&src->ring, ring_unref);
    }
    if (src->fd >= 0) {
        shutdown(src->fd, SHUT_RDWR);
        close(src->fd);
        src->fd = -1;
    }
    g_clear_pointer(&src->pending, g_free);
    g_clear_pointer(&src->converter, gst_video_converter_free);
    src->received = 0;
    src->flash_due = src->torch_due = 0;
    src->flashed = FALSE;
    src->awaiting_tag = TRUE;
}

static gboolean start(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    src->frames = 0;
    src->last_pts = GST_CLOCK_TIME_NONE;
    src->flushing = FALSE;
    src->request_flash = src->request_torch = FALSE;
    return TRUE;
}

static gboolean stop(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GST_OBJECT_LOCK(src);
    close_camera(src);
    GST_OBJECT_UNLOCK(src);
    return TRUE;
}

static gboolean set_caps(GstBaseSrc *base, GstCaps *caps)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GstVideoInfo info;
    if (!gst_video_info_from_caps(&info, caps) || GST_VIDEO_INFO_FORMAT(&info) != GST_VIDEO_FORMAT_NV12)
        return FALSE;
    for (int mode = 0; mode < MARBLE_MODE_COUNT; ++mode) {
        if ((unsigned)info.width != marble_modes[mode].width ||
            (unsigned)info.height != marble_modes[mode].height)
            continue;
        GST_OBJECT_LOCK(src);
        if (src->mode != mode) close_camera(src);
        src->mode = mode;
        src->output = info;
        GST_OBJECT_UNLOCK(src);
        return TRUE;
    }
    return FALSE;
}

static gboolean connect_camera(MarbleSrc *src, gboolean shm, gboolean zoom_handshake, gint64 deadline)
{
    GST_OBJECT_LOCK(src);
    char id = src_device_id(src);
    guint zoom = src->zoom_x100;
    GST_OBJECT_UNLOCK(src);
    int fd = open_camera(id, src->mode, shm, zoom_handshake, zoom);
    if (fd < 0) {
        GST_ELEMENT_ERROR(src, RESOURCE, OPEN_READ, ("Camera service unavailable"), ("%s", CAMERA_SOCKET));
        return FALSE;
    }
    GST_OBJECT_LOCK(src);
    src->fd = fd;
    src->try_shm = shm;
    src->zoom_handshake = zoom_handshake;
    src->sent_zoom_x100 = zoom;
    src->session_id = id;
    src->awaiting_mode = src->awaiting_tag = TRUE;
    src->first_deadline = deadline ? deadline :
        g_get_monotonic_time() + (src->frames ? FRAME_TIMEOUT : FIRST_FRAME_TIMEOUT);
    GST_OBJECT_UNLOCK(src);
    return TRUE;
}

static gboolean unlock(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GST_OBJECT_LOCK(src);
    src->flushing = TRUE;
    GST_OBJECT_UNLOCK(src);
    return TRUE;
}
static gboolean unlock_stop(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GST_OBJECT_LOCK(src);
    src->flushing = FALSE;
    GST_OBJECT_UNLOCK(src);
    return TRUE;
}
static gboolean accept_mode(MarbleSrc *src, char reply)
{
    if (reply != 'a' && reply != 'a' + src->mode) return FALSE;
    const struct marble_mode *mode = &marble_modes[reply - 'a'];
    gst_video_info_set_format(&src->input, GST_VIDEO_FORMAT_NV12, mode->width, mode->height);
    if (src->input.size > MARBLE_MAX_FRAME) return FALSE;
    if (reply != 'a' + src->mode) {
        /* When native high resolution is absent, scale the largest centered
         * VGA rectangle of the requested aspect, preserving square pixels. */
        int width = src->input.width, height = src->input.height;
        if (width * src->output.height > height * src->output.width)
            width = (height * src->output.width / src->output.height) & ~3;
        else
            height = (width * src->output.height / src->output.width) & ~3;
        GstStructure *config = gst_structure_new("marble-vga-fallback",
            GST_VIDEO_CONVERTER_OPT_SRC_X, G_TYPE_INT, (src->input.width - width) / 2,
            GST_VIDEO_CONVERTER_OPT_SRC_Y, G_TYPE_INT, (src->input.height - height) / 2,
            GST_VIDEO_CONVERTER_OPT_SRC_WIDTH, G_TYPE_INT, width,
            GST_VIDEO_CONVERTER_OPT_SRC_HEIGHT, G_TYPE_INT, height, NULL);
        src->input.fps_n = src->output.fps_n;
        src->input.fps_d = src->output.fps_d;
        src->converter = gst_video_converter_new(&src->input, &src->output, config);
        if (!src->converter) return FALSE;
        GST_WARNING_OBJECT(src, "Native %dx%d unavailable, using 640x480 Camera3 input",
            src->output.width, src->output.height);
    }
    src->awaiting_mode = FALSE;
    return TRUE;
}

static GstBuffer *output_frame(MarbleSrc *src, GstBuffer *raw)
{
    if (!src->converter) return raw;
    GstBuffer *out = gst_buffer_new_allocate(NULL, src->output.size, NULL);
    GstVideoFrame input, output;
    gboolean mapped = gst_video_frame_map(&input, &src->input, raw, GST_MAP_READ);
    if (mapped && gst_video_frame_map(&output, &src->output, out, GST_MAP_WRITE)) {
        gst_video_converter_frame(src->converter, &input, &output);
        gst_video_frame_unmap(&output);
    } else {
        gst_clear_buffer(&out);
    }
    if (mapped) gst_video_frame_unmap(&input);
    gst_buffer_unref(raw);
    return out;
}

/* Called with the source lock held. Serialize the packet with slot returns
 * and light commands. Retry EAGAIN during the next create or property set. */
static void send_zoom(MarbleSrc *src)
{
    if (!src->zoom_ready || src->zoom_x100 == src->sent_zoom_x100) return;
    const guint8 cmd[] = {MARBLE_ZOOM_COMMAND(src->zoom_x100)};
    if (src->ring) g_mutex_lock(&src->ring->lock);
    ssize_t n;
    do n = send(src->fd, cmd, sizeof(cmd), MSG_NOSIGNAL); while (n < 0 && errno == EINTR);
    if (n == sizeof(cmd)) src->sent_zoom_x100 = src->zoom_x100;
    else if (n >= 0 || errno != EAGAIN) shutdown(src->fd, SHUT_RDWR);
    if (src->ring) g_mutex_unlock(&src->ring->lock);
}

static void publish_zoom_limit(MarbleSrc *src, gfloat maximum)
{
    GST_OBJECT_LOCK(src);
    gboolean current = src_device_id(src) == src->session_id;
    if (current) {
        src->max_zoom = maximum;
        src->zoom_ready = src->zoom_handshake;
        send_zoom(src);
    }
    GST_OBJECT_UNLOCK(src);
    if (current) g_object_notify(G_OBJECT(src), "max-zoom");
}

static void service_commands(MarbleSrc *src)
{
    const gint64 now = g_get_monotonic_time();
    GST_OBJECT_LOCK(src);
    send_zoom(src);
    char cmd = 0;
    if (src->request_torch && now >= src->torch_due) cmd = 'T';
    if (src->request_flash && !src->flash_due) cmd = 'F';
    if (cmd && send(src->fd, &cmd, 1, MSG_NOSIGNAL) == 1) {
        if (cmd == 'T') src->torch_due = now + 250 * G_TIME_SPAN_MILLISECOND;
        if (cmd == 'F') src->flash_due = now + 350 * G_TIME_SPAN_MILLISECOND;
    }
    GST_OBJECT_UNLOCK(src);
}

static GstFlowReturn create(GstPushSrc *base, GstBuffer **output)
{
    MarbleSrc *src = (MarbleSrc *)base;
    if (src->mode < 0) return GST_FLOW_NOT_NEGOTIATED;
    GST_OBJECT_LOCK(src);
    if (src->fd >= 0 && src_device_id(src) != src->session_id) close_camera(src);
    GST_OBJECT_UNLOCK(src);
    if (src->fd < 0 && !connect_camera(src, TRUE, TRUE, 0)) return GST_FLOW_ERROR;
    const char *reason = "socket error";
    gint64 deadline = src->awaiting_mode ? src->first_deadline : g_get_monotonic_time() + FRAME_TIMEOUT;
    if (!src->awaiting_mode) service_commands(src);
    GstBuffer *raw = NULL;
    while (!raw) {
        GST_OBJECT_LOCK(src);
        gboolean flushing = src->flushing;
        GST_OBJECT_UNLOCK(src);
        if (flushing) return GST_FLOW_FLUSHING;
        struct pollfd p = {.fd = src->fd, .events = POLLIN};
        if (src->ring) {
            g_mutex_lock(&src->ring->lock);
            ring_notify(src->ring);
            if (src->ring->released) p.events |= POLLOUT;
            g_mutex_unlock(&src->ring->lock);
        }
        int rc = poll(&p, 1, 50);
        if (g_get_monotonic_time() >= deadline) {
            reason = "frame deadline exceeded";
            goto failure;
        }
        if (rc == 0 || (rc < 0 && errno == EINTR)) continue;
        if (rc < 0) goto failure;
        if (!(p.revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL))) continue;

        char reply;
        int shared = -1;
        ssize_t n;
        if (src->awaiting_mode && src->try_shm) {
            n = read_mode(src->fd, &reply, &shared);
            if (n == 0 || (n > 0 && shared < 0) || (n < 0 && errno == ECONNRESET)) {
                /* No fd with a mode byte means SHM is unavailable. An older
                 * worker closes an unknown handshake without replying. */
                gboolean legacy_shm = src->zoom_handshake && n <= 0;
                gboolean socket_zoom = src->zoom_handshake && n > 0;
                GST_OBJECT_LOCK(src);
                close_camera(src);
                GST_OBJECT_UNLOCK(src);
                if (!connect_camera(src, legacy_shm, socket_zoom, deadline)) return GST_FLOW_ERROR;
                continue;
            }
        } else if (!src->awaiting_mode && src->zoom_handshake &&
                src->zoom_limit_bytes < sizeof(src->zoom_limit_wire)) {
            n = recv(src->fd, src->zoom_limit_wire + src->zoom_limit_bytes,
                sizeof(src->zoom_limit_wire) - src->zoom_limit_bytes, MSG_DONTWAIT);
            if (n > 0) {
                src->zoom_limit_bytes += (guint)n;
                if (src->zoom_limit_bytes == sizeof(src->zoom_limit_wire)) {
                    gfloat maximum = marble_decode_zoom_limit(src->zoom_limit_wire);
                    if (!(maximum >= 1.0f && maximum <= UINT16_MAX / 100.0f)) {
                        reason = "invalid Camera3 zoom limit";
                        goto failure;
                    }
                    publish_zoom_limit(src, maximum);
                    service_commands(src);
                }
                continue;
            }
        } else if (src->awaiting_mode || src->awaiting_tag || src->ring) {
            n = recv(src->fd, &reply, 1, MSG_DONTWAIT);
        } else {
            if (!src->pending) src->pending = g_malloc(src->input.size);
            n = recv(src->fd, src->pending + src->received, src->input.size - src->received, MSG_DONTWAIT);
        }
        if (n < 0 && (errno == EINTR || errno == EAGAIN)) continue;
        if (n <= 0) {
            if (!n) reason = "peer closed";
            goto failure;
        }
        if (src->awaiting_mode) {
            gboolean valid = accept_mode(src, reply);
            if (shared >= 0) {
                if (valid) src->ring = ring_map(shared, src->fd, src->input.size);
                close(shared);
                valid = valid && src->ring != NULL;
            }
            if (!valid) {
                reason = "invalid Camera3 mode reply or shared mapping";
                goto failure;
            }
            GST_INFO_OBJECT(src, "Camera3 transport=%s|slots=%u", src->ring ? "shm" : "socket",
                src->ring ? MARBLE_SHM_SLOTS : 0);
            if (!src->zoom_handshake) {
                publish_zoom_limit(src, 1.0f);
                service_commands(src);
            }
        } else if (src->awaiting_tag) {
            if (reply != 'V' && reply != 'F') {
                reason = "invalid Camera3 frame tag";
                goto failure;
            }
            src->flashed = reply == 'F';
            src->awaiting_tag = FALSE;
        } else if (src->ring) {
            raw = wrap_slot(src->ring, (guint8)reply, src->input.size);
            if (!raw) {
                reason = "invalid or still-held Camera3 slot";
                goto failure;
            }
        } else {
            src->received += (gsize)n;
            if (src->received == src->input.size)
                raw = gst_buffer_new_wrapped(g_steal_pointer(&src->pending), src->input.size);
        }
        if (!raw) continue;
        src->awaiting_tag = TRUE;
        src->received = 0;
        GST_OBJECT_LOCK(src);
        gboolean discard = src->request_flash && !src->flashed &&
            (!src->flash_due || g_get_monotonic_time() < src->flash_due);
        if (!discard) src->request_flash = FALSE;
        GST_OBJECT_UNLOCK(src);
        if (discard) {
            gst_clear_buffer(&raw);
            service_commands(src);
        }
    }
    if (src->flashed) GST_INFO_OBJECT(src, "Flash capture exposure at %dx%d", src->output.width, src->output.height);
    *output = output_frame(src, raw);
    if (!*output) {
        reason = "frame conversion failed";
        goto failure;
    }
    src->last_frame = g_get_monotonic_time();
    if (++src->session_frames == 1) src->first_frame = src->last_frame;
    if (src->session_frames % 120 == 0) source_metrics(src, "streaming");
    if (++src->frames == 1 || src->frames == 3)
        GST_INFO_OBJECT(src, "NV12 frame %u bytes=%zu size=%dx%d", src->frames, src->output.size,
            src->output.width, src->output.height);
    /* Use the pipeline clock so a slow exposure, switch or renegotiation
     * cannot compress time relative to pulsesrc. Raw NV12 has no reorder. */
    GstClockTime pts = gst_element_get_current_running_time(GST_ELEMENT(src));
    if (!GST_CLOCK_TIME_IS_VALID(pts)) pts = 0;
    if (GST_CLOCK_TIME_IS_VALID(src->last_pts) && pts <= src->last_pts) pts = src->last_pts + 1;
    GST_BUFFER_PTS(*output) = GST_BUFFER_DTS(*output) = src->last_pts = pts;
    GST_BUFFER_DURATION(*output) = gst_util_uint64_scale_int(GST_SECOND, 1, 30);
    return GST_FLOW_OK;

failure:
    GST_ELEMENT_ERROR(src, RESOURCE, READ, ("Camera stream interrupted"),
        ("%s while waiting for frame %u (%zu bytes)", reason, src->frames + 1, src->received));
    stop(GST_BASE_SRC(src));
    return GST_FLOW_ERROR;
}

static void finalize(GObject *obj)
{
    MarbleSrc *src = (MarbleSrc *)obj;
    stop(GST_BASE_SRC(src));
    g_free(src->device);
    G_OBJECT_CLASS(marble_src_parent_class)->finalize(obj);
}
static void marble_src_class_init(MarbleSrcClass *type)
{
    GstElementClass *ec = GST_ELEMENT_CLASS(type);
    GObjectClass *oc = G_OBJECT_CLASS(type);
    oc->set_property = set_device;
    oc->get_property = get_device;
    oc->finalize = finalize;
    g_object_class_install_property(oc, PROP_DEVICE,
        g_param_spec_string("device", "Camera ID", "Camera3 logical ID", "0", G_PARAM_READWRITE));
    g_object_class_install_property(oc, PROP_MAX_ZOOM,
        g_param_spec_float("max-zoom", "Maximum zoom", "Camera3 digital zoom limit",
            1.0f, G_MAXFLOAT, 1.0f, G_PARAM_READABLE | G_PARAM_STATIC_STRINGS));
    gst_element_class_set_static_metadata(ec, "Marble Camera3", "Source/Video", "CPU-readable Camera3 frames", "Marble");
    gst_element_class_add_static_pad_template(ec, &pad);
    GstBaseSrcClass *bc = GST_BASE_SRC_CLASS(type);
    bc->set_caps = set_caps;
    bc->start = start;
    bc->stop = stop;
    bc->unlock = unlock;
    bc->unlock_stop = unlock_stop;
    GST_PUSH_SRC_CLASS(type)->create = create;
}
static void marble_src_init(MarbleSrc *src)
{
    src->device = g_strdup("0");
    src->fd = -1;
    src->mode = -1;
    src->zoom_x100 = MARBLE_ZOOM_1X;
    src->max_zoom = 1.0f;
    gst_base_src_set_live(GST_BASE_SRC(src), TRUE);
    gst_base_src_set_format(GST_BASE_SRC(src), GST_FORMAT_TIME);
}

/* Qt 5.6 enumerates the camera-device integer range on its camerabin source.
 * The stock wrapper still handles its three pads and still capture. */
enum { PROP_CAMERA_ID = 1, PROP_ANGLE, PROP_DIRECTION, PROP_VIDEO_TORCH,
       PROP_SUPPORTED_FLASH, PROP_PHOTO_FIRST };
static GQuark camera_id_key, flash_key, torch_key, vf_tag_sent;
static GstBaseCameraSrcClass *wrapper_capture_class;

/* Qt may replace video-source with the VIDEOSRC factory, and selects its
 * device property directly in that case. Resolve the active child. */
static MarbleSrc *camera_source(GObject *obj)
{
    GstElement *video = NULL;
    g_object_get(obj, "video-source", &video, NULL);
    if (video && G_TYPE_CHECK_INSTANCE_TYPE(video, marble_src_get_type()))
        return (MarbleSrc *)video;
    if (video) gst_object_unref(video);
    return NULL;
}

static int camera_id(GObject *obj)
{
    MarbleSrc *src = camera_source(obj);
    if (!src) return GPOINTER_TO_INT(g_object_get_qdata(obj, camera_id_key));
    GST_OBJECT_LOCK(src);
    int id = src_device_id(src) == '1';
    GST_OBJECT_UNLOCK(src);
    gst_object_unref(src);
    return id;
}

static void camera_set_zoom(GstBaseCameraSrc *base, gfloat zoom)
{
    /* GstBaseCameraSrc already stored the property. Leave the wrapper's
     * GstDigitalZoom at its default 1x and apply zoom upstream of all pads. */
    MarbleSrc *src = camera_source(G_OBJECT(base));
    if (!src) return;
    GST_OBJECT_LOCK(src);
    src->zoom_x100 = (guint)(zoom * 100.0f + 0.5f);
    send_zoom(src);
    GST_OBJECT_UNLOCK(src);
    gst_object_unref(src);
}

static void camera_sync_device(GObject *obj, int camera)
{
    if (camera == GPOINTER_TO_INT(g_object_get_qdata(obj, camera_id_key))) return;
    g_object_set_qdata(obj, camera_id_key, GINT_TO_POINTER(camera));
    g_object_set_qdata(obj, vf_tag_sent, NULL);
    g_object_set_qdata(obj, flash_key, GINT_TO_POINTER(GST_PHOTOGRAPHY_FLASH_MODE_OFF));
    g_object_set_qdata(obj, torch_key, NULL);
    g_object_set(obj, "zoom", 1.0, NULL);
}

static void camera_device_changed(GObject *src, GParamSpec *spec, GObject *obj)
{
    (void)src;
    (void)spec;
    camera_sync_device(obj, camera_id(obj));
}

static void camera_limit_changed(GstBaseCameraSrc *base, GParamSpec *spec, gpointer unused)
{
    (void)spec;
    (void)unused;
    if (base->zoom > base->max_zoom) g_object_set(base, "zoom", (double)base->max_zoom, NULL);
}

static gboolean camera_construct_pipeline(GstBaseCameraSrc *base)
{
    if (!wrapper_capture_class->construct_pipeline(base)) return FALSE;
    GObject *obj = G_OBJECT(base);
    MarbleSrc *src = camera_source(obj);
    if (src) {
        /* Sailfish Qt also writes the selected ID directly on video-source. */
        g_signal_handlers_disconnect_by_func(src, camera_device_changed, obj);
        g_signal_connect_object(src, "notify::device", G_CALLBACK(camera_device_changed), obj, 0);
        camera_sync_device(obj, camera_id(obj));
        camera_set_zoom(base, base->zoom);
        gst_object_unref(src);
    }
    return TRUE;
}

static GstPadProbeReturn tag_viewfinder(GstPad *pad, GstPadProbeInfo *info, gpointer unused)
{
    (void)unused;
    GstElement *parent = gst_pad_get_parent_element(pad);
    if (!parent) return GST_PAD_PROBE_OK;
    GObject *obj = G_OBJECT(parent);
    if (GST_PAD_PROBE_INFO_TYPE(info) & GST_PAD_PROBE_TYPE_EVENT_DOWNSTREAM) {
        GstEventType type = GST_EVENT_TYPE(GST_PAD_PROBE_INFO_EVENT(info));
        if (type == GST_EVENT_STREAM_START || type == GST_EVENT_CAPS)
            g_object_set_qdata(obj, vf_tag_sent, NULL);
    } else if (g_object_replace_qdata(obj, vf_tag_sent, NULL, GINT_TO_POINTER(1), NULL, NULL)) {
        const char *orientation = camera_id(obj) == 1 ? "rotate-270" : "rotate-90";
        GstTagList *tags = gst_tag_list_new(GST_TAG_IMAGE_ORIENTATION, orientation, NULL);
        /* This enters the event probe again. Only stream-start and caps clear the flag. */
        gst_pad_push_event(pad, gst_event_new_tag(tags));
    }
    gst_object_unref(parent);
    return GST_PAD_PROBE_OK;
}

static gboolean flash_supported(GObject *obj)
{
    return camera_id(obj) == 0;
}

static void set_light(GObject *obj, gboolean flash, gboolean torch)
{
    MarbleSrc *src = camera_source(obj);
    if (!src) return;
    GST_OBJECT_LOCK(src);
    if (g_strcmp0(src->device, "0")) flash = torch = FALSE;
    if (src->request_torch && !torch && src->fd >= 0)
        (void)send(src->fd, "O", 1, MSG_NOSIGNAL);
    src->request_flash = flash;
    src->request_torch = torch;
    src->flash_due = 0;
    if (!torch) src->torch_due = 0;
    GST_OBJECT_UNLOCK(src);
    gst_object_unref(src);
}

static gboolean photo_set_flash(GstPhotography *photo, GstPhotographyFlashMode mode)
{
    GObject *obj = G_OBJECT(photo);
    if (mode != GST_PHOTOGRAPHY_FLASH_MODE_OFF &&
        (mode != GST_PHOTOGRAPHY_FLASH_MODE_ON || !flash_supported(obj))) return FALSE;
    g_object_set_qdata(obj, flash_key, GINT_TO_POINTER(mode));
    GST_INFO_OBJECT(obj, "Flash mode set to %d", mode);
    return TRUE;
}

static gboolean photo_get_flash(GstPhotography *photo, GstPhotographyFlashMode *mode)
{
    GObject *obj = G_OBJECT(photo);
    *mode = flash_supported(obj) ? GPOINTER_TO_INT(g_object_get_qdata(obj, flash_key)) : GST_PHOTOGRAPHY_FLASH_MODE_OFF;
    return TRUE;
}

static GstPhotographyCaps photo_capabilities(GstPhotography *photo)
{
    return flash_supported(G_OBJECT(photo)) ? GST_PHOTOGRAPHY_CAPS_FLASH : GST_PHOTOGRAPHY_CAPS_NONE;
}

static gboolean photo_get_ev(GstPhotography *photo, gfloat *ev)
{
    (void)photo;
    *ev = 0.0;
    return TRUE;
}

static gboolean photo_get_scene(GstPhotography *photo, GstPhotographySceneMode *mode)
{
    (void)photo;
    *mode = GST_PHOTOGRAPHY_SCENE_MODE_AUTO;
    return TRUE;
}

static void photo_set_autofocus(GstPhotography *photo, gboolean on)
{
    if (!on) return;
    /* Camera3 runs continuous AF in hardware. Complete QCamera::searchAndLock()
     * immediately so jolla-camera shutter press does not hang in Searching. */
    GstStructure *st = gst_structure_new(GST_PHOTOGRAPHY_AUTOFOCUS_DONE,
        "status", G_TYPE_INT, GST_PHOTOGRAPHY_FOCUS_STATUS_SUCCESS, NULL);
    gst_element_post_message(GST_ELEMENT(photo),
        gst_message_new_element(GST_OBJECT(photo), st));
}

static void photo_init(gpointer klass, gpointer unused)
{
    (void)unused;
    GstPhotographyInterface *iface = klass;
    iface->set_flash_mode = photo_set_flash;
    iface->get_flash_mode = photo_get_flash;
    iface->get_capabilities = photo_capabilities;
    iface->get_ev_compensation = photo_get_ev;
    iface->get_scene_mode = photo_get_scene;
    iface->set_autofocus = photo_set_autofocus;
}

static void camera_set(GObject *obj, guint id, const GValue *val, GParamSpec *spec)
{
    switch (id) {
    case PROP_CAMERA_ID: {
        int camera = g_value_get_int(val);
        g_object_set_qdata(obj, vf_tag_sent, NULL);
        if (camera == camera_id(obj)) break;
        set_light(obj, FALSE, FALSE);
        MarbleSrc *video = camera_source(obj);
        if (video) {
            g_object_set(video, "device", camera == 1 ? "1" : "0", NULL);
            gst_object_unref(video);
        }
        camera_sync_device(obj, camera);
        break;
    }
    case PROP_VIDEO_TORCH: {
        gboolean torch = flash_supported(obj) && g_value_get_boolean(val);
        g_object_set_qdata(obj, torch_key, GINT_TO_POINTER(torch));
        if (!torch) set_light(obj, FALSE, FALSE);
        break;
    }
    default:
        if (id < PROP_PHOTO_FIRST) G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec);
        else if (!strcmp(spec->name, "flash-mode")) photo_set_flash((GstPhotography *)obj, g_value_get_enum(val));
    }
}

static void camera_get(GObject *obj, guint id, GValue *val, GParamSpec *spec)
{
    int camera = camera_id(obj);
    switch (id) {
    case PROP_CAMERA_ID: case PROP_DIRECTION: g_value_set_int(val, camera); break;
    case PROP_ANGLE: g_value_set_int(val, camera ? 270 : 90); break;
    case PROP_VIDEO_TORCH: g_value_set_boolean(val, GPOINTER_TO_INT(g_object_get_qdata(obj, torch_key))); break;
    case PROP_SUPPORTED_FLASH: {
        const gint modes[] = {GST_PHOTOGRAPHY_FLASH_MODE_OFF, GST_PHOTOGRAPHY_FLASH_MODE_ON};
        g_value_take_variant(val, g_variant_ref_sink(g_variant_new_fixed_array(G_VARIANT_TYPE_INT32,
            modes, flash_supported(obj) ? 2 : 1, sizeof(modes[0]))));
        break;
    }
    default:
        if (id < PROP_PHOTO_FIRST) {
            G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec);
        } else if (!strcmp(spec->name, "flash-mode")) {
            GstPhotographyFlashMode mode;
            photo_get_flash((GstPhotography *)obj, &mode);
            g_value_set_enum(val, mode);
        } else if (!strcmp(spec->name, "capabilities")) {
            g_value_set_ulong(val, photo_capabilities((GstPhotography *)obj));
        } else {
            g_param_value_set_default(spec, val);
        }
    }
}

static GstPadProbeReturn arm_capture_flash(GstPad *pad, GstPadProbeInfo *info, gpointer data)
{
    /* The wrapper's blocking probe selects imgsrc and its caps first.
     * Drop the in-flight preview buffer and wait for a marked exposure. */
    (void)data;
    MarbleSrc *src = (MarbleSrc *)gst_pad_get_parent_element(pad);
    if (!src) return GST_PAD_PROBE_REMOVE;
    GST_OBJECT_LOCK(src);
    src->request_flash = TRUE;
    src->flash_due = 0;
    GST_OBJECT_UNLOCK(src);
    gst_object_unref(src);
    gst_pad_remove_probe(pad, GST_PAD_PROBE_INFO_ID(info));
    return GST_PAD_PROBE_DROP;
}

static gboolean camera_start_capture(GstBaseCameraSrc *base)
{
    GObject *obj = G_OBJECT(base);
    gboolean image = base->mode == MODE_IMAGE;
    GstPhotographyFlashMode flash;
    photo_get_flash((GstPhotography *)obj, &flash);
    set_light(obj, FALSE, !image && GPOINTER_TO_INT(g_object_get_qdata(obj, torch_key)));
    GstPad *pad = NULL;
    gulong probe = 0;
    if (image && flash == GST_PHOTOGRAPHY_FLASH_MODE_ON) {
        MarbleSrc *src = camera_source(obj);
        if (src) {
            pad = gst_element_get_static_pad(GST_ELEMENT(src), "src");
            probe = gst_pad_add_probe(pad, GST_PAD_PROBE_TYPE_BUFFER, arm_capture_flash, NULL, NULL);
            gst_object_unref(src);
        }
    }
    gboolean started = wrapper_capture_class->start_capture(base);
    if (!started) {
        if (probe) gst_pad_remove_probe(pad, probe);
        set_light(obj, FALSE, FALSE);
    } else if (image) {
        /* Sailfish qt5-qtmultimedia emits QCameraImageCapture::imageExposed on
         * this bus message, driving the jolla-camera shutter sound and capture
         * animation. Stock wrappercamerabinsrc does not post it. */
        gst_element_post_message(GST_ELEMENT(base),
            gst_message_new_element(GST_OBJECT(base),
                gst_structure_new_empty("photo-capture-start")));
    }
    if (pad) gst_object_unref(pad);
    return started;
}

static void camera_stop_capture(GstBaseCameraSrc *base)
{
    set_light(G_OBJECT(base), FALSE, FALSE);
    wrapper_capture_class->stop_capture(base);
}

static GstElementClass *wrapper_class;
static GstStateChangeReturn camera_change_state(GstElement *element, GstStateChange transition)
{
    GstStateChangeReturn rc = wrapper_class->change_state(element, transition);
    /* Qt starts with readyForCapture=false and subscribes after construction.
     * Publish the stock wrapper's initial value, then its normal capture
     * notifications continue through the inherited property. */
    if (transition == GST_STATE_CHANGE_PAUSED_TO_PLAYING && rc != GST_STATE_CHANGE_FAILURE)
        g_object_notify(G_OBJECT(element), "ready-for-capture");
    return rc;
}
static void camera_class_init(gpointer klass, gpointer unused)
{
    (void)unused;
    wrapper_class = GST_ELEMENT_CLASS(g_type_class_peek_parent(klass));
    wrapper_capture_class = GST_BASE_CAMERA_SRC_CLASS(wrapper_class);
    GST_BASE_CAMERA_SRC_CLASS(klass)->construct_pipeline = camera_construct_pipeline;
    GST_BASE_CAMERA_SRC_CLASS(klass)->set_zoom = camera_set_zoom;
    GST_BASE_CAMERA_SRC_CLASS(klass)->start_capture = camera_start_capture;
    GST_BASE_CAMERA_SRC_CLASS(klass)->stop_capture = camera_stop_capture;
    GST_ELEMENT_CLASS(klass)->change_state = camera_change_state;
    GObjectClass *oc = G_OBJECT_CLASS(klass);
    oc->set_property = camera_set;
    oc->get_property = camera_get;
    g_object_class_install_property(oc, PROP_CAMERA_ID, g_param_spec_int("camera-device", "Camera ID",
        "Logical Camera3 ID", 0, 1, 0, G_PARAM_READWRITE));
    g_object_class_install_property(oc, PROP_ANGLE, g_param_spec_int("sensor-mount-angle", "Mount angle",
        "Sensor mount angle in degrees", 0, 359, 90, G_PARAM_READABLE));
    g_object_class_install_property(oc, PROP_DIRECTION, g_param_spec_int("sensor-direction", "Facing",
        "Rear (0) or front (1)", 0, 1, 0, G_PARAM_READABLE));
    g_object_class_install_property(oc, PROP_VIDEO_TORCH, g_param_spec_boolean("video-torch", "Video torch",
        "Light only while recording", FALSE, G_PARAM_READWRITE));
    g_object_class_install_property(oc, PROP_SUPPORTED_FLASH, g_param_spec_variant("supported-flash-modes",
        "Flash modes", "Photography flash modes", G_VARIANT_TYPE("ai"), NULL, G_PARAM_READABLE));
    gpointer photo = g_type_default_interface_ref(GST_TYPE_PHOTOGRAPHY);
    guint count = 0;
    GParamSpec **properties = g_object_interface_list_properties(photo, &count);
    for (guint i = 0; i < count; ++i) {
        if (!g_object_class_find_property(oc, properties[i]->name))
            g_object_class_override_property(oc, PROP_PHOTO_FIRST + i, properties[i]->name);
    }
    g_free(properties);
    g_type_default_interface_unref(photo);
}
static gboolean droid_can_encode_h264(void)
{
    void *library = dlopen("libdroidmedia.so", RTLD_LOCAL | RTLD_NOW);
    if (!library) return FALSE;
    bool (*supports)(DroidMediaCodecMetaData *, bool) = dlsym(library, "droid_media_codec_is_supported");
    DroidMediaCodecMetaData request = {.type = "video/avc"};
    gboolean available = supports && supports(&request, true);
    dlclose(library);
    return available;
}

static void choose_video_encoder(void)
{
    static gsize selected;
    if (!g_once_init_enter(&selected)) return;
    GstElementFactory *droid = gst_element_factory_find("droidvenc");
    gboolean available = droid && droid_can_encode_h264();
    if (droid) gst_object_unref(droid);
    if (available) {
        GST_INFO("H.264 encoder available from droidvenc");
    } else {
        GError *error = NULL;
        GstPlugin *plugin = gst_plugin_load_file(
            "/usr/libexec/marble-camera-capture-v3/camera/openh264/libgstmarbleh264.so", &error);
        if (plugin) {
            GstElementFactory *encoder = gst_element_factory_find("marbleopenh264enc");
            if (encoder) {
                gst_plugin_feature_set_rank(GST_PLUGIN_FEATURE(encoder), GST_RANK_PRIMARY + 2);
                gst_object_unref(encoder);
                GST_INFO("H.264 encoder available from marbleopenh264enc");
            }
            gst_object_unref(plugin);
        } else {
            GST_WARNING("Camera OpenH264 encoder unavailable: %s", error->message);
            g_error_free(error);
        }
    }
    g_once_init_leave(&selected, 1);
}

static void camera_init(GTypeInstance *obj, gpointer klass)
{
    (void)klass;
    GST_BASE_CAMERA_SRC(obj)->max_zoom = 1.0f;
    g_signal_connect(obj, "notify::max-zoom", G_CALLBACK(camera_limit_changed), NULL);
    choose_video_encoder();
    GstElement *video = g_object_new(marble_src_get_type(), NULL);
    gst_object_ref_sink(video);
    g_object_set(obj, "video-source", video, NULL);
    g_object_set_qdata(G_OBJECT(obj), flash_key, GINT_TO_POINTER(GST_PHOTOGRAPHY_FLASH_MODE_OFF));
    gst_object_unref(video);
    GstPad *pad = gst_element_get_static_pad(GST_ELEMENT(obj), "vfsrc");
    if (pad) {
        gst_pad_add_probe(pad, GST_PAD_PROBE_TYPE_EVENT_DOWNSTREAM | GST_PAD_PROBE_TYPE_BUFFER,
            tag_viewfinder, NULL, NULL);
        gst_object_unref(pad);
    }
}
static gboolean plugin_init(GstPlugin *plugin)
{
    GST_DEBUG_CATEGORY_INIT(marble_camera_debug, "marblecamera", 0, "Marble Camera3 source");
    /* The scanner can see this DSO before it has indexed the stock wrapper. */
    GstPlugin *wrapper = gst_plugin_load_file("/usr/lib64/gstreamer-1.0/libgstcamerabin.so", NULL);
    if (!wrapper) return FALSE;
    gst_object_unref(wrapper);
    GstElementFactory *factory = gst_element_factory_find("wrappercamerabinsrc");
    if (!factory) return FALSE;
    GstPluginFeature *loaded = gst_plugin_feature_load(GST_PLUGIN_FEATURE(factory));
    gst_object_unref(factory);
    if (!loaded) return FALSE;
    GType parent = gst_element_factory_get_element_type(GST_ELEMENT_FACTORY(loaded));
    GTypeQuery query;
    g_type_query(parent, &query);
    camera_id_key = g_quark_from_static_string("marble-camera-id");
    flash_key = g_quark_from_static_string("marble-camera-flash");
    torch_key = g_quark_from_static_string("marble-camera-torch");
    vf_tag_sent = g_quark_from_static_string("marble-viewfinder-tag-sent");
    GType type = g_type_register_static_simple(parent, "MarbleCameraBinSrc", query.class_size,
        camera_class_init, query.instance_size, camera_init, 0);
    static const GInterfaceInfo photo_info = {.interface_init = photo_init};
    g_type_add_interface_static(type, GST_TYPE_PHOTOGRAPHY, &photo_info);
    gst_object_unref(loaded);
    return gst_element_register(plugin, "marblecamsrc", GST_RANK_NONE, marble_src_get_type()) &&
        gst_element_register(plugin, "marblecamerabin", GST_RANK_NONE, type);
}
GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, marblecamera, "Marble Camera3 capture",
    plugin_init, "3.0", "LGPL", PACKAGE, "https://sailfishos.org/")
