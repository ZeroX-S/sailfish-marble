// SPDX-License-Identifier: MIT
#include <gst/gst.h>
#include <stdbool.h>
#include <dirent.h>
#include <stdio.h>
#include <string.h>
#include <sys/prctl.h>
#include <unistd.h>

struct counts {
    guint64 buffers, bytes;
    bool nonzero, plain;
    char format[12];
};

struct test {
    struct counts video, audio;
    bool droid_video, droid_audio, constrained;
};

static void consume(GstElement *sink, GstBuffer *buffer, GstPad *pad, gpointer opaque)
{
    (void)sink;
    struct counts *count = opaque;
    count->buffers++;
    count->bytes += gst_buffer_get_size(buffer);
    GstCaps *caps = gst_pad_get_current_caps(pad);
    if (caps) {
        const GstCapsFeatures *features = gst_caps_get_features(caps, 0);
        count->plain = gst_caps_features_contains(features, GST_CAPS_FEATURE_MEMORY_SYSTEM_MEMORY) &&
                       !gst_caps_features_contains(features, "memory:DroidMediaQueueBuffer");
        const char *format = gst_structure_get_string(gst_caps_get_structure(caps, 0), "format");
        if (format)
            g_strlcpy(count->format, format, sizeof count->format);
        gst_caps_unref(caps);
    }
    if (!count->nonzero) {
        GstMapInfo map;
        if (gst_buffer_map(buffer, &map, GST_MAP_READ)) {
            for (gsize i = 0; i < map.size && !count->nonzero; i++)
                count->nonzero = map.data[i] != 0;
            gst_buffer_unmap(buffer, &map);
        }
    }
}

static void element_added(GstBin *outer, GstBin *inner, GstElement *element, gpointer opaque)
{
    (void)outer;
    (void)inner;
    struct test *test = opaque;
    GstElementFactory *factory = gst_element_get_factory(element);
    if (!factory)
        return;
    const char *name = gst_plugin_feature_get_name(GST_PLUGIN_FEATURE(factory));
    test->droid_video |= !strcmp(name, "droidvdec");
    test->droid_audio |= !strcmp(name, "droidadec");
}

static GstElement *playbin(struct test *test, const char *path, GstElement **video, GstElement **audio)
{
    GstElement *bin = gst_element_factory_make("playbin", NULL);
    *video = gst_element_factory_make("fakesink", "video_check");
    *audio = gst_element_factory_make("fakesink", "audio_check");
    if (!bin || !*video || !*audio)
        return NULL;
    gst_object_ref_sink(*video);
    gst_object_ref_sink(*audio);
    g_signal_connect(bin, "deep-element-added", G_CALLBACK(element_added), test);
    char *uri = gst_filename_to_uri(path, NULL);
    g_object_set(bin, "uri", uri, "video-sink", *video, "audio-sink", *audio, NULL);
    g_free(uri);
    return bin;
}

static GstElement *explicit_decode(struct test *test, const char *path, const char *format,
                                   GstElement **video, GstElement **audio)
{
    char *description = g_strdup_printf(
        "filesrc name=source ! qtdemux name=q "
        "q.video_0 ! queue ! droidvdec ! video/x-raw,format=%s ! fakesink name=video_check "
        "q.audio_0 ! queue ! droidadec ! fakesink name=audio_check", format);
    GError *error = NULL;
    GstElement *bin = gst_parse_launch(description, &error);
    g_free(description);
    if (error || !bin) {
        fprintf(stderr, "explicit pipeline: %s\n", error ? error->message : "unavailable");
        g_clear_error(&error);
        if (bin)
            gst_object_unref(bin);
        return NULL;
    }
    GstElement *src = gst_bin_get_by_name(GST_BIN(bin), "source");
    g_object_set(src, "location", path, NULL);
    gst_object_unref(src);
    *video = gst_bin_get_by_name(GST_BIN(bin), "video_check");
    *audio = gst_bin_get_by_name(GST_BIN(bin), "audio_check");
    test->droid_video = test->droid_audio = true;
    return bin;
}

static bool run(GstElement *bin)
{
    GstBus *bus = gst_element_get_bus(bin);
    const GstStateChangeReturn state = gst_element_set_state(bin, GST_STATE_PLAYING);
    GstMessage *message = gst_bus_timed_pop_filtered(bus, 12 * GST_SECOND, GST_MESSAGE_EOS | GST_MESSAGE_ERROR);
    bool valid = state != GST_STATE_CHANGE_FAILURE && message && GST_MESSAGE_TYPE(message) == GST_MESSAGE_EOS;
    if (!valid && message && GST_MESSAGE_TYPE(message) == GST_MESSAGE_ERROR) {
        GError *error;
        gchar *details;
        gst_message_parse_error(message, &error, &details);
        fprintf(stderr, "%s: %s\n", error->message, details ? details : "");
        g_error_free(error);
        g_free(details);
    }
    if (message)
        gst_message_unref(message);
    gst_element_set_state(bin, GST_STATE_NULL);
    gst_object_unref(bus);
    return valid;
}

static int decode(const char *mode, const char *path)
{
    struct test test = {.constrained = strcmp(mode, "playbin") != 0};
    GstElement *video = NULL, *audio = NULL;
    GstElement *bin = test.constrained ? explicit_decode(&test, path,
        !strcmp(mode, "explicit-nv12") ? "NV12" : "I420", &video, &audio) :
                                       playbin(&test, path, &video, &audio);
    if (!bin || !video || !audio)
        return 1;
    GstElement *sinks[] = {video, audio};
    struct counts *inputs[] = {&test.video, &test.audio};
    for (unsigned int i = 0; i < 2; i++) {
        g_object_set(sinks[i], "signal-handoffs", TRUE, "sync", FALSE, NULL);
        g_signal_connect(sinks[i], "handoff", G_CALLBACK(consume), inputs[i]);
    }
    gint64 begin = g_get_monotonic_time();
    bool valid = run(bin);
    gint64 elapsed = g_get_monotonic_time() - begin;
    gst_object_unref(video);
    gst_object_unref(audio);
    gst_object_unref(bin);
    struct counts *v = &test.video, *a = &test.audio;
    valid = valid && test.droid_video && test.droid_audio && v->plain && a->plain &&
            v->buffers > 1 && a->buffers > 1 && v->nonzero && a->nonzero &&
            (!strcmp(v->format, "I420") || !strcmp(v->format, "NV12"));
    printf("gst_droid_decode=%s|pipeline=%s|path=%s|video_buffers=%" G_GUINT64_FORMAT
           "|video_bytes=%" G_GUINT64_FORMAT "|audio_bytes=%" G_GUINT64_FORMAT
           "|wall_us=%" G_GINT64_FORMAT "|raw_memory=%u|format=%s|droidvdec=%u|droidadec=%u\n",
           valid ? "passed" : "failed", mode, path, v->buffers, v->bytes, a->bytes, elapsed,
           v->plain, v->format, test.droid_video, test.droid_audio);
    return valid ? 0 : 1;
}

static int encode_aac(const char *path)
{
    const char description[] = "audiotestsrc num-buffers=16 ! "
        "audio/x-raw,format=S16LE,rate=48000,channels=1 ! droidaenc ! "
        "aacparse ! audio/mpeg,stream-format=adts ! filesink name=output";
    GstElement *bin = gst_parse_launch(description, NULL);
    if (!bin)
        return 1;
    GstElement *sink = gst_bin_get_by_name(GST_BIN(bin), "output");
    g_object_set(sink, "location", path, NULL);
    gst_object_unref(sink);
    bool valid = run(bin);
    gst_object_unref(bin);
    FILE *data = valid ? fopen(path, "rb") : NULL;
    int first = data ? fgetc(data) : EOF;
    int second = data ? fgetc(data) : EOF;
    if (data)
        fclose(data);
    valid = first == 0xff && second >= 0 && (second & 0xf0) == 0xf0;
    printf("gst_droid_aac_encode=%s|format=ADTS\n", valid ? "passed" : "failed");
    return valid ? 0 : 1;
}

static int encode_vp9(const char *path)
{
    const char description[] = "videotestsrc num-buffers=9 ! "
        "video/x-raw,format=I420,width=176,height=144,framerate=15/1 ! "
        "droidvenc bitrate=240000 ! video/x-vp9 ! webmmux ! filesink name=output";
    GError *error = NULL;
    GstElement *bin = gst_parse_launch(description, &error);
    if (!bin || error) {
        fprintf(stderr, "VP9 pipeline: %s\n", error ? error->message : "unavailable");
        g_clear_error(&error);
        if (bin)
            gst_object_unref(bin);
        return 1;
    }
    GstElement *sink = gst_bin_get_by_name(GST_BIN(bin), "output");
    g_object_set(sink, "location", path, NULL);
    gst_object_unref(sink);
    gint64 begin = g_get_monotonic_time();
    bool valid = run(bin);
    gint64 elapsed = g_get_monotonic_time() - begin;
    gst_object_unref(bin);
    printf("gst_droid_vp9_encode=%s|container=WebM|wall_us=%" G_GINT64_FORMAT "\n", valid ? "passed" : "failed", elapsed);
    return valid ? 0 : 1;
}

/* Compare quiescent resources in the same sandbox process after each round. */
static int soak(const char *lane)
{
    if (strcmp(lane, "solo") && strcmp(lane, "left") && strcmp(lane, "right"))
        return 2;
    char output[100];
    snprintf(output, sizeof output, "/home/defaultuser/Videos/worker10-%s.webm", lane);
    for (int cycle = 1; cycle <= 20; cycle++) {
        for (int j = 0; j < 2; j++) {
            const char *path = j ? "/home/defaultuser/Videos/vp9.mp4" : "/home/defaultuser/Videos/h264.mp4";
            if (decode("explicit", path) || decode("playbin", path))
                return 1;
        }
        if (encode_vp9(output))
            return 1;
        DIR *dir = opendir("/proc/self/fd");
        if (!dir)
            return 1;
        int fds = -1; /* Exclude the fd used for this scan. */
        struct dirent *entry;
        while ((entry = readdir(dir)))
            if (entry->d_name[0] != '.')
                fds++;
        closedir(dir);
        FILE *status = fopen("/proc/self/status", "r");
        if (!status)
            return 1;
        char line[256];
        long rss = -1;
        while (fgets(line, sizeof line, status))
            if (sscanf(line, "VmRSS: %ld", &rss) == 1)
                break;
        fclose(status);
        if (rss < 0)
            return 1;
        printf("codec_snapshot lane=%s cycle=%d rss_kib=%ld fds=%d monotonic_us=%" G_GINT64_FORMAT "\n",
               lane, cycle, rss, fds, g_get_monotonic_time());
        fflush(stdout);
        if (!g_strcmp0(g_getenv("MARBLE_SOAK_PAUSE_MS"), "350"))
            g_usleep(350000);
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 1 && argc != 3)
        return 2;
    const int seccomp = prctl(PR_GET_SECCOMP, 0, 0, 0, 0);
    const int nnp = prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0);
    printf("gst_sandbox_uid=%u|seccomp=%d|nonewprivs=%d\n", getuid(), seccomp, nnp);
    if (getuid() != 100000 || seccomp != 2 || nnp != 1)
        return 2;
    gst_init(NULL, NULL);
    const char *lane = g_getenv("MARBLE_SOAK_LANE");
    if (argc == 1 && lane)
        return soak(lane);
    if (argc == 1) {
        const char *modes[] = {"explicit", "playbin"};
        const char *videos[] = {"h264", "vp9"};
        int status = 0;
        for (unsigned int i = 0; i < 2; i++) {
            for (unsigned int j = 0; j < 2; j++) {
                char path[128];
                snprintf(path, sizeof path, "/home/defaultuser/Videos/%s.mp4", videos[j]);
                int result = decode(modes[i], path);
                printf("codec_case=%s|file=%s|status=%d\n", modes[i], videos[j], result);
                status |= result;
            }
        }
        status |= decode("explicit-nv12", "/home/defaultuser/Videos/vp9.mp4");
        status |= encode_aac("/home/defaultuser/Videos/test.aac");
        status |= encode_vp9("/home/defaultuser/Videos/test.webm");
        return status;
    }
    if (!strcmp(argv[1], "encode-aac"))
        return encode_aac(argv[2]);
    if (!strcmp(argv[1], "playbin") || !strcmp(argv[1], "explicit") || !strcmp(argv[1], "explicit-nv12"))
        return decode(argv[1], argv[2]);
    return 2;
}
