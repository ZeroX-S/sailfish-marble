// SPDX-License-Identifier: GPL-2.0-only
#include <gst/gst.h>

struct frames {
    gint preview;
    gint video;
    gint keyframes;
    gint codec_data;
    gint recording_eos;
};

static void preview_frame(GstElement *sink, GstBuffer *buffer, GstPad *pad,
                          gpointer data)
{
    struct frames *frames = data;
    (void)sink;
    (void)pad;
    if (gst_buffer_get_size(buffer) > 0)
        g_atomic_int_inc(&frames->preview);
}

static void video_frame(GstElement *sink, GstBuffer *buffer, GstPad *pad,
                        gpointer data)
{
    struct frames *frames = data;
    (void)sink;
    if (!GST_BUFFER_PTS_IS_VALID(buffer) || gst_buffer_get_size(buffer) == 0)
        return;
    GstCaps *caps = gst_pad_get_current_caps(pad);
    if (!caps)
        return;
    const GstStructure *format = gst_caps_get_structure(caps, 0);
    const GValue *codec_data = gst_structure_get_value(format, "codec_data");
    if (codec_data && GST_VALUE_HOLDS_BUFFER(codec_data) &&
        gst_buffer_get_size(gst_value_get_buffer(codec_data)) > 0)
        g_atomic_int_set(&frames->codec_data, 1);
    gst_caps_unref(caps);
    g_atomic_int_inc(&frames->video);
    if (!GST_BUFFER_FLAG_IS_SET(buffer, GST_BUFFER_FLAG_DELTA_UNIT))
        g_atomic_int_inc(&frames->keyframes);
}

static gboolean wait_frames(GstBus *bus, gint *counter, gint minimum,
                            gint timeout_ms)
{
    const gint64 deadline = g_get_monotonic_time() + timeout_ms * G_TIME_SPAN_MILLISECOND;
    do {
        GstMessage *message = gst_bus_timed_pop_filtered(bus, 100 * GST_MSECOND,
                                                        GST_MESSAGE_ERROR);
        if (message) {
            GError *error = NULL;
            gchar *details = NULL;
            gst_message_parse_error(message, &error, &details);
            g_printerr("GStreamer %s: %s\n%s\n", GST_OBJECT_NAME(message->src),
                       error->message, details ? details : "");
            g_clear_error(&error);
            g_free(details);
            gst_message_unref(message);
            return FALSE;
        }
        if (g_atomic_int_get(counter) >= minimum)
            return TRUE;
    } while (g_get_monotonic_time() < deadline);
    return FALSE;
}

static GstPadProbeReturn watch_recording_eos(GstPad *pad, GstPadProbeInfo *info,
                                            gpointer data)
{
    struct frames *frames = data;
    (void)pad;
    if (GST_EVENT_TYPE(GST_PAD_PROBE_INFO_EVENT(info)) == GST_EVENT_EOS)
        g_atomic_int_set(&frames->recording_eos, 1);
    return GST_PAD_PROBE_OK;
}

int main(int argc, char **argv)
{
    gst_init(&argc, &argv);
    const gchar *output = g_getenv("MARBLE_GST_DROID_RECORDING");
    GError *error = NULL;
    const gchar *description =
        "droidcamsrc name=camera mode=2 target-bitrate=2500000 "
        "camera.vfsrc ! video/x-raw(memory:DroidMediaQueueBuffer),width=1280,height=960 ! "
        "fakesink name=preview sync=false async=false signal-handoffs=true "
        "camera.vidsrc ! video/x-h264,width=1280,height=960 ! tee name=capture "
        "capture. ! queue ! fakesink name=video sync=false async=false signal-handoffs=true";
    gchar *full = g_strconcat(description, output && *output ?
        " capture. ! queue ! h264parse ! mp4mux ! filesink name=recording async=false" : "", NULL);
    GstElement *pipeline = gst_parse_launch(full, &error);
    g_free(full);
    if (error) {
        g_printerr("GStreamer pipeline: %s\n", error->message);
        g_clear_error(&error);
        if (pipeline)
            gst_object_unref(pipeline);
        return 1;
    }
    if (!pipeline)
        return 1;

    GstElement *camera = gst_bin_get_by_name(GST_BIN(pipeline), "camera");
    const gchar *expected_plugin = g_getenv("MARBLE_GST_DROID_PLUGIN");
    if (expected_plugin && *expected_plugin) {
        GstPluginFeature *factory = GST_PLUGIN_FEATURE(gst_element_get_factory(camera));
        GstPlugin *plugin = gst_plugin_feature_get_plugin(factory);
        const gchar *filename = plugin ? gst_plugin_get_filename(plugin) : NULL;
        const gboolean matches = !g_strcmp0(filename, expected_plugin);
        g_print("marble_gst_droid_plugin=%s|path=%s\n", matches ? "ready" : "blocked",
                filename ? filename : "none");
        if (plugin)
            gst_object_unref(plugin);
        if (!matches) {
            gst_object_unref(camera);
            gst_object_unref(pipeline);
            return 1;
        }
    }
    GstElement *preview = gst_bin_get_by_name(GST_BIN(pipeline), "preview");
    GstElement *video = gst_bin_get_by_name(GST_BIN(pipeline), "video");
    GstElement *recording = gst_bin_get_by_name(GST_BIN(pipeline), "recording");
    GstBus *bus = gst_element_get_bus(pipeline);
    struct frames frames = {0};
    g_signal_connect(preview, "handoff", G_CALLBACK(preview_frame), &frames);
    g_signal_connect(video, "handoff", G_CALLBACK(video_frame), &frames);
    if (recording) {
        g_object_set(recording, "location", output, NULL);
        GstPad *sink = gst_element_get_static_pad(recording, "sink");
        gst_pad_add_probe(sink, GST_PAD_PROBE_TYPE_EVENT_DOWNSTREAM, watch_recording_eos,
                          &frames, NULL);
        gst_object_unref(sink);
    }

    gboolean preview_ready = gst_element_set_state(pipeline, GST_STATE_PLAYING) != GST_STATE_CHANGE_FAILURE &&
        wait_frames(bus, &frames.preview, 4, 5000);
    gboolean video_ready = FALSE;
    if (preview_ready) {
        g_print("marble_gst_droid_capture=starting\n");
        g_signal_emit_by_name(camera, "start-capture");
        g_print("marble_gst_droid_capture=started\n");
        video_ready = wait_frames(bus, &frames.video, 8, 7000);
        g_print("marble_gst_droid_capture=stopping|h264_frames=%d\n",
                g_atomic_int_get(&frames.video));
        g_signal_emit_by_name(camera, "stop-capture");
        g_print("marble_gst_droid_capture=stopped\n");
    }
    const gboolean recording_ready = !recording ||
        (video_ready && wait_frames(bus, &frames.recording_eos, 1, 3000));
    const gboolean stopped = gst_element_set_state(pipeline, GST_STATE_NULL) != GST_STATE_CHANGE_FAILURE;
    const gboolean ready = preview_ready && video_ready && stopped && recording_ready &&
        g_atomic_int_get(&frames.codec_data) && g_atomic_int_get(&frames.keyframes) > 0;
    g_print("marble_gst_droid_video=%s|preview=%d|h264_frames=%d|keyframes=%d|codec_data=%d|stopped=%d|recording_eos=%d\n",
            ready ? "ready" : "blocked", g_atomic_int_get(&frames.preview),
            g_atomic_int_get(&frames.video), g_atomic_int_get(&frames.keyframes),
            g_atomic_int_get(&frames.codec_data), stopped, g_atomic_int_get(&frames.recording_eos));
    if (recording)
        gst_object_unref(recording);
    gst_object_unref(bus);
    gst_object_unref(video);
    gst_object_unref(preview);
    gst_object_unref(camera);
    gst_object_unref(pipeline);
    return ready ? 0 : 1;
}
