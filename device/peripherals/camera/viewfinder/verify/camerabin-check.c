#include <gst/gst.h>
#include <stdio.h>
static gint frames;
static void frame(GstElement *sink, GstBuffer *buf, GstPad *pad, gpointer data)
{
    (void)sink; (void)buf; (void)pad; (void)data;
    g_atomic_int_inc(&frames);
}
int main(int argc, char **argv)
{
    gst_init(&argc,&argv);
    GstElement *bin=gst_element_factory_make("camerabin", NULL);
    GstElement *camera=gst_element_factory_make("marblecamerabin", NULL);
    GstElement *sink=gst_element_factory_make("fakesink", NULL);
    if (!bin || !camera || !sink) return 1;
    g_object_set(camera,"camera-device",1,NULL);
    g_object_set(sink,"signal-handoffs",TRUE,"sync",FALSE,NULL);
    g_signal_connect(sink,"handoff",G_CALLBACK(frame),NULL);
    g_object_set(bin,"camera-source",camera,"viewfinder-sink",sink,"mode",1,
        "location","/tmp/marble-fixture.jpg",NULL);
    if (gst_element_set_state(bin,GST_STATE_PLAYING)==GST_STATE_CHANGE_FAILURE) return 2;
    GstBus *bus = gst_element_get_bus(bin);
    gboolean requested=FALSE, done=FALSE;
    for (unsigned i=0; i<400 && !done; ++i) {
        GstMessage *m=gst_bus_timed_pop_filtered(bus, 100*GST_MSECOND, GST_MESSAGE_ELEMENT | GST_MESSAGE_ERROR);
        if (m) {
            if (GST_MESSAGE_TYPE(m)==GST_MESSAGE_ERROR) {
                GError *e=NULL; gchar *debug=NULL;
                gst_message_parse_error(m,&e,&debug);
                g_printerr("%s: %s\n",e->message,debug); return 3;
            }
            const GstStructure *s=gst_message_get_structure(m);
            done=s && gst_structure_has_name(s,"image-done");
            gst_message_unref(m);
        }
        if (!requested && g_atomic_int_get(&frames)>=3) {
            g_signal_emit_by_name(bin,"start-capture"); requested=TRUE;
        }
    }
    printf("camerabin_preview=%d|image_done=%d\n",g_atomic_int_get(&frames),done);
    gst_element_set_state(bin,GST_STATE_NULL);
    gst_object_unref(bus); gst_object_unref(bin);
    return !done;
}
