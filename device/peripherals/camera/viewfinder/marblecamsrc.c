#include <gst/base/gstpushsrc.h>
#include <errno.h>
#include <poll.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define PACKAGE "marble-camera"
GST_DEBUG_CATEGORY_STATIC(marble_camera_debug);
#define GST_CAT_DEFAULT marble_camera_debug
#define FIRST_FRAME_TIMEOUT (25 * G_TIME_SPAN_SECOND)
#define FRAME_TIMEOUT (6 * G_TIME_SPAN_SECOND)
#define FRAME_BYTES (640u * 480u * 3 / 2)
#define CAMERA_SOCKET "/usr/share/jolla-camera/marble.sock"

typedef struct {
    GstPushSrc parent;
    gchar *device;
    int fd;
    gboolean flushing;
    gint64 first_deadline;
    guint8 *pending;
    gsize received;
    guint frames;
} MarbleSrc;
typedef GstPushSrcClass MarbleSrcClass;
G_DEFINE_TYPE(MarbleSrc, marble_src, GST_TYPE_PUSH_SRC)

enum { PROP_DEVICE = 1 };
static GstStaticPadTemplate pad = GST_STATIC_PAD_TEMPLATE("src", GST_PAD_SRC, GST_PAD_ALWAYS,
    GST_STATIC_CAPS("video/x-raw,format=NV12,width=640,height=480,framerate=0/1,pixel-aspect-ratio=1/1"));

static void set_device(GObject *obj, guint id, const GValue *value, GParamSpec *spec)
{
    MarbleSrc *src = (MarbleSrc *)obj;
    if (id != PROP_DEVICE) { G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec); return; }
    GST_OBJECT_LOCK(src);
    g_free(src->device);
    src->device = g_value_dup_string(value);
    GST_OBJECT_UNLOCK(src);
}
static void get_device(GObject *obj, guint id, GValue *value, GParamSpec *spec)
{
    MarbleSrc *src = (MarbleSrc *)obj;
    if (id != PROP_DEVICE) { G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec); return; }
    GST_OBJECT_LOCK(src);
    g_value_set_string(value, src->device);
    GST_OBJECT_UNLOCK(src);
}
static int open_camera(char id)
{
    const struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = CAMERA_SOCKET};
    if (!id) return -1;
    /* Normally a pending switch connects immediately to the listener backlog. */
    for (unsigned attempt = 0; attempt < 5; ++attempt) {
        int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        if (fd < 0) break;
        if (connect(fd, (const struct sockaddr *)&addr, sizeof(addr)) == 0) {
            ssize_t written;
            do written = send(fd, &id, 1, MSG_NOSIGNAL); while (written < 0 && errno == EINTR);
            if (written == 1) return fd;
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

static gboolean start(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GST_OBJECT_LOCK(src);
    char id = !g_strcmp0(src->device, "0") ? '0' : !g_strcmp0(src->device, "1") ? '1' : 0;
    GST_OBJECT_UNLOCK(src);
    gint64 deadline = g_get_monotonic_time() + FIRST_FRAME_TIMEOUT;
    int fd = open_camera(id);
    if (fd < 0) {
        GST_ELEMENT_ERROR(src, RESOURCE, OPEN_READ, ("Camera service unavailable"), ("%s", CAMERA_SOCKET));
        return FALSE;
    }
    GST_OBJECT_LOCK(src);
    src->fd = fd;
    src->first_deadline = deadline;
    src->frames = 0;
    src->flushing = FALSE;
    GST_OBJECT_UNLOCK(src);
    return TRUE;
}
static gboolean stop(GstBaseSrc *base)
{
    MarbleSrc *src = (MarbleSrc *)base;
    GST_OBJECT_LOCK(src);
    if (src->fd >= 0) {
        shutdown(src->fd, SHUT_RDWR);
        close(src->fd);
    }
    src->fd = -1;
    g_clear_pointer(&src->pending, g_free);
    src->received = 0;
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
static GstFlowReturn create(GstPushSrc *base, GstBuffer **output)
{
    MarbleSrc *src = (MarbleSrc *)base;
    if (!src->pending) src->pending = g_malloc(FRAME_BYTES);
    GstFlowReturn flow = GST_FLOW_OK;
    gint64 deadline = src->frames ? g_get_monotonic_time() + FRAME_TIMEOUT : src->first_deadline;
    const char *reason = "socket error";
    while (src->received < FRAME_BYTES) {
        GST_OBJECT_LOCK(src);
        gboolean flushing = src->flushing;
        GST_OBJECT_UNLOCK(src);
        if (flushing) { flow = GST_FLOW_FLUSHING; break; }
        struct pollfd p = {.fd = src->fd, .events = POLLIN};
        int rc = poll(&p, 1, 100);
        if (g_get_monotonic_time() >= deadline) {
            reason = "frame deadline exceeded";
            flow = GST_FLOW_ERROR;
            break;
        }
        if (rc == 0 || (rc < 0 && errno == EINTR)) continue;
        if (rc < 0) { flow = GST_FLOW_ERROR; break; }
        ssize_t n = recv(src->fd, src->pending + src->received, FRAME_BYTES - src->received, 0);
        if (n < 0 && (errno == EINTR || errno == EAGAIN)) continue;
        if (n <= 0) {
            if (!n) reason = "peer closed";
            flow = GST_FLOW_ERROR;
            break;
        }
        src->received += (gsize)n;
    }
    if (flow != GST_FLOW_OK) {
        if (flow == GST_FLOW_ERROR) {
            shutdown(src->fd, SHUT_RDWR);
            GST_ELEMENT_ERROR(src, RESOURCE, READ, ("Camera stream interrupted"),
                ("%s while waiting for frame %u (%zu bytes)", reason, src->frames + 1, src->received));
        }
        return flow;
    }
    ++src->frames;
    if (src->frames == 1 || src->frames == 3)
        GST_INFO_OBJECT(src, "NV12 frame %u bytes=%u", src->frames, FRAME_BYTES);
    *output = gst_buffer_new_wrapped(src->pending, FRAME_BYTES);
    src->pending = NULL;
    src->received = 0;
    return GST_FLOW_OK;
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
    gst_element_class_set_static_metadata(ec, "Marble Camera3", "Source/Video", "CPU-readable Camera3 frames", "Marble");
    gst_element_class_add_static_pad_template(ec, &pad);
    GstBaseSrcClass *bc = GST_BASE_SRC_CLASS(type);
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
    gst_base_src_set_live(GST_BASE_SRC(src), TRUE);
    gst_base_src_set_format(GST_BASE_SRC(src), GST_FORMAT_TIME);
    gst_base_src_set_do_timestamp(GST_BASE_SRC(src), TRUE);
}

/* Qt 5.6 enumerates the camera-device integer range on its camerabin source.
 * The stock wrapper still handles its three pads, zoom and still capture. */
enum { PROP_CAMERA_ID = 1, PROP_ANGLE, PROP_DIRECTION };
static GQuark camera_id_key;
static void camera_set(GObject *obj, guint id, const GValue *val, GParamSpec *spec)
{
    if (id != PROP_CAMERA_ID) { G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec); return; }
    int camera = g_value_get_int(val);
    g_object_set_qdata(obj, camera_id_key, GINT_TO_POINTER(camera));
    GstElement *video = NULL;
    g_object_get(obj, "video-source", &video, NULL);
    if (video) {
        g_object_set(video, "device", camera == 1 ? "1" : "0", NULL);
        gst_object_unref(video);
    }
}
static void camera_get(GObject *obj, guint id, GValue *val, GParamSpec *spec)
{
    int camera = GPOINTER_TO_INT(g_object_get_qdata(obj, camera_id_key));
    switch (id) {
    case PROP_CAMERA_ID: case PROP_DIRECTION: g_value_set_int(val, camera); break;
    case PROP_ANGLE: g_value_set_int(val, camera ? 270 : 90); break;
    default: G_OBJECT_WARN_INVALID_PROPERTY_ID(obj, id, spec);
    }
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
}
static void camera_init(GTypeInstance *obj, gpointer klass)
{
    (void)klass;
    GstElement *video = g_object_new(marble_src_get_type(), NULL);
    gst_object_ref_sink(video);
    g_object_set(obj, "video-source", video, NULL);
    gst_object_unref(video);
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
    GType type = g_type_register_static_simple(parent, "MarbleCameraBinSrc", query.class_size,
        camera_class_init, query.instance_size, camera_init, 0);
    gst_object_unref(loaded);
    return gst_element_register(plugin, "marblecamsrc", GST_RANK_NONE, marble_src_get_type()) &&
        gst_element_register(plugin, "marblecamerabin", GST_RANK_NONE, type);
}
GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, marblecamera, "Marble Camera3 viewfinder",
    plugin_init, "2.0", "LGPL", PACKAGE, "https://sailfishos.org/")
