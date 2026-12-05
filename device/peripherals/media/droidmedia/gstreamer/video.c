// SPDX-License-Identifier: LGPL-2.1-or-later
#include "native.h"

#include <gst/video/gstvideodecoder.h>
#include <gst/video/gstvideoencoder.h>

#define DROID_FRAME_UNIT 1000

typedef struct {
    GstVideoDecoder parent;
    struct droid_session codec;
    GstVideoCodecState *input;
    GstVideoInfo output;
} GstDroidVDec;

typedef GstVideoDecoderClass GstDroidVDecClass;
G_DEFINE_TYPE(GstDroidVDec, gst_droid_vdec, GST_TYPE_VIDEO_DECODER)

static GstStaticPadTemplate decoder_input = GST_STATIC_PAD_TEMPLATE(
    "sink", GST_PAD_SINK, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_VIDEO_INPUT));
static GstStaticPadTemplate decoder_output = GST_STATIC_PAD_TEMPLATE(
    "src", GST_PAD_SRC, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_VIDEO_RAW));

static gboolean decoder_configure(GstVideoDecoder *decoder, GstVideoCodecState *state)
{
    GstDroidVDec *self = (GstDroidVDec *)decoder;
    const GstStructure *caps = gst_caps_get_structure(state->caps, 0);
    GstBuffer *config = droid_caps_config(caps);
    struct codec_msg request = {.width = state->info.width, .height = state->info.height};
    gboolean opened = droid_open(&self->codec, &request, droid_caps_mime(caps), config);
    gst_clear_buffer(&config);
    if (!opened)
        return FALSE;
    if (self->input)
        gst_video_codec_state_unref(self->input);
    self->input = gst_video_codec_state_ref(state);
    gst_video_info_init(&self->output);
    return TRUE;
}

static gboolean decoder_negotiate(GstDroidVDec *self, guint width, guint height)
{
    GstVideoDecoder *decoder = &self->parent;
    GstVideoFormat format = GST_VIDEO_FORMAT_I420;
    GstCaps *allowed = gst_pad_get_allowed_caps(GST_VIDEO_DECODER_SRC_PAD(decoder));
    if (allowed) {
        GstCaps *i420 = gst_caps_new_simple("video/x-raw",
                                          "format", G_TYPE_STRING, "I420",
                                          "width", G_TYPE_INT, width,
                                          "height", G_TYPE_INT, height, NULL);
        if (!gst_caps_can_intersect(allowed, i420))
            format = GST_VIDEO_FORMAT_NV12;
        gst_caps_unref(i420);
        gst_caps_unref(allowed);
    }
    GstVideoCodecState *state = gst_video_decoder_set_output_state(decoder, format,
                                                                   width, height, self->input);
    if (!state)
        return FALSE;
    self->output = state->info;
    gst_video_codec_state_unref(state);
    return gst_video_decoder_negotiate(decoder);
}

static GstFlowReturn decoded_video(gpointer instance, const struct codec_msg *msg, GstBuffer *pixels)
{
    GstDroidVDec *self = instance;
    GstVideoDecoder *decoder = &self->parent;
    if (msg->format != MARBLE_I420 || msg->width < 1 || msg->height < 1)
        return GST_FLOW_ERROR;
    GstVideoCodecFrame *frame = NULL;
    if (msg->pts >= DROID_FRAME_UNIT)
        frame = gst_video_decoder_get_frame(decoder, msg->pts / DROID_FRAME_UNIT - 1);
    if (!frame)
        return GST_FLOW_OK;
    if ((self->output.width != msg->width || self->output.height != msg->height) &&
        !decoder_negotiate(self, msg->width, msg->height)) {
        gst_video_codec_frame_unref(frame);
        return GST_FLOW_NOT_NEGOTIATED;
    }
    GstFlowReturn flow = gst_video_decoder_allocate_output_frame(decoder, frame);
    if (flow == GST_FLOW_OK && !droid_copy_video(frame->output_buffer, pixels, &self->output))
        flow = GST_FLOW_ERROR;
    if (flow != GST_FLOW_OK) {
        gst_video_codec_frame_unref(frame);
        return flow;
    }
    return gst_video_decoder_finish_frame(decoder, frame);
}

static GstFlowReturn decoder_handle(GstVideoDecoder *decoder, GstVideoCodecFrame *frame)
{
    GstDroidVDec *self = (GstDroidVDec *)decoder;
    const gint64 token = ((gint64)frame->system_frame_number + 1) * DROID_FRAME_UNIT;
    const guint flags = GST_VIDEO_CODEC_FRAME_IS_SYNC_POINT(frame) ? CODEC_KEY : 0;
    GstFlowReturn flow = droid_process(&self->codec, frame->input_buffer, token, flags,
                                       decoded_video, self);
    gst_video_codec_frame_unref(frame);
    return flow;
}

static GstFlowReturn decoder_finish(GstVideoDecoder *decoder)
{
    GstDroidVDec *self = (GstDroidVDec *)decoder;
    GstFlowReturn result = droid_drain(&self->codec, decoded_video, self);
    if (result != GST_FLOW_OK)
        return result;
    GstVideoCodecFrame *frame;
    while ((frame = gst_video_decoder_get_oldest_frame(decoder))) {
        result = gst_video_decoder_drop_frame(decoder, frame);
        if (result != GST_FLOW_OK)
            return result;
    }
    return GST_FLOW_OK;
}

static gboolean decoder_flush(GstVideoDecoder *decoder)
{
    return droid_flush(&((GstDroidVDec *)decoder)->codec);
}

static GstFlowReturn decoder_drain(GstVideoDecoder *decoder)
{
    const GstFlowReturn flow = decoder_finish(decoder);
    if (flow != GST_FLOW_OK)
        return flow;
    return decoder_flush(decoder) ? GST_FLOW_OK : GST_FLOW_ERROR;
}

static gboolean decoder_stop(GstVideoDecoder *decoder)
{
    GstDroidVDec *self = (GstDroidVDec *)decoder;
    droid_close(&self->codec);
    if (self->input)
        gst_video_codec_state_unref(self->input);
    self->input = NULL;
    return TRUE;
}

static void gst_droid_vdec_init(GstDroidVDec *self)
{
    self->codec = (struct droid_session){.fd = -1, .element = GST_ELEMENT(self)};
    gst_video_decoder_set_packetized(&self->parent, TRUE);
    gst_video_decoder_set_needs_format(&self->parent, TRUE);
}

static void gst_droid_vdec_class_init(GstDroidVDecClass *class)
{
    GstElementClass *element = GST_ELEMENT_CLASS(class);
    gst_element_class_set_static_metadata(element, "Marble video decoder", "Codec/Decoder/Video",
        "Decode via the native Marble codec broker", "Marble Sailfish port");
    gst_element_class_add_static_pad_template(element, &decoder_input);
    gst_element_class_add_static_pad_template(element, &decoder_output);
    class->set_format = decoder_configure;
    class->handle_frame = decoder_handle;
    class->finish = decoder_finish;
    class->drain = decoder_drain;
    class->flush = decoder_flush;
    class->stop = decoder_stop;
}

typedef struct {
    GstVideoEncoder parent;
    struct droid_session codec;
    GstVideoCodecState *input;
    GstBuffer *headers;
    const char *mime;
    guint fps;
    guint bitrate;
} GstDroidVEnc;

typedef GstVideoEncoderClass GstDroidVEncClass;
G_DEFINE_TYPE(GstDroidVEnc, gst_droid_venc, GST_TYPE_VIDEO_ENCODER)

static GstStaticPadTemplate encoder_input = GST_STATIC_PAD_TEMPLATE(
    "sink", GST_PAD_SINK, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_VIDEO_RAW));
static GstStaticPadTemplate encoder_output = GST_STATIC_PAD_TEMPLATE(
    "src", GST_PAD_SRC, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_VIDEO_OUTPUT));

static gboolean encoder_open(GstDroidVEnc *self)
{
    const GstVideoInfo *info = &self->input->info;
    struct codec_msg request = {.flags = CODEC_ENCODE, .width = info->width, .height = info->height,
        .format = GST_VIDEO_INFO_FORMAT(info) == GST_VIDEO_FORMAT_NV12 ? MARBLE_NV12 : MARBLE_I420,
        .stride = info->width, .slice = info->height, .fps = self->fps, .bitrate = self->bitrate};
    return droid_open(&self->codec, &request, self->mime, NULL);
}

static gboolean encoder_configure(GstVideoEncoder *encoder, GstVideoCodecState *input)
{
    GstDroidVEnc *self = (GstDroidVEnc *)encoder;
    if (self->input)
        gst_video_codec_state_unref(self->input);
    self->input = gst_video_codec_state_ref(input);
    gst_clear_buffer(&self->headers);
    const GstVideoInfo *info = &input->info;
    if ((info->width | info->height) & 1)
        return FALSE;
    self->fps = info->fps_n && info->fps_d ?
        CLAMP(gst_util_uint64_scale_round(info->fps_n, 1, info->fps_d), 1, 240) : 30;
    GstCaps *allowed = gst_pad_get_allowed_caps(GST_VIDEO_ENCODER_SRC_PAD(encoder));
    GstCaps *options = gst_static_pad_template_get_caps(&encoder_output);
    gboolean ready = FALSE;
    for (guint i = 0; i < gst_caps_get_size(options) && !ready; i++) {
        GstCaps *candidate = gst_caps_copy_nth(options, i);
        const GstStructure *caps = gst_caps_get_structure(candidate, 0);
        self->mime = droid_caps_mime(caps);
        if ((!allowed || gst_caps_can_intersect(allowed, candidate)) && encoder_open(self)) {
            GstVideoCodecState *state = gst_video_encoder_set_output_state(encoder, candidate, input);
            gst_video_codec_state_unref(state);
            ready = gst_video_encoder_negotiate(encoder);
        } else {
            gst_caps_unref(candidate);
        }
    }
    if (allowed)
        gst_caps_unref(allowed);
    gst_caps_unref(options);
    return ready;
}

static GstFlowReturn encoded_video(gpointer instance, const struct codec_msg *msg, GstBuffer *packet)
{
    GstDroidVEnc *self = instance;
    GstVideoEncoder *encoder = &self->parent;
    if (msg->flags & CODEC_CONFIG) {
        if (self->headers)
            self->headers = gst_buffer_append(self->headers, gst_buffer_ref(packet));
        else
            self->headers = gst_buffer_ref(packet);
        return GST_FLOW_OK;
    }
    GstVideoCodecFrame *frame = NULL;
    if (msg->pts > 0) {
        guint64 number = gst_util_uint64_scale_round(msg->pts, self->fps, G_USEC_PER_SEC);
        if (number)
            frame = gst_video_encoder_get_frame(encoder, number - 1);
    }
    if (!frame)
        frame = gst_video_encoder_get_oldest_frame(encoder);
    if (!frame)
        return GST_FLOW_OK;
    frame->output_buffer = gst_buffer_copy(packet);
    if (self->headers) {
        frame->output_buffer = gst_buffer_append(self->headers, frame->output_buffer);
        self->headers = NULL;
    }
    if (msg->flags & CODEC_KEY)
        GST_VIDEO_CODEC_FRAME_SET_SYNC_POINT(frame);
    else
        GST_VIDEO_CODEC_FRAME_UNSET_SYNC_POINT(frame);
    return gst_video_encoder_finish_frame(encoder, frame);
}

static GstFlowReturn encoder_handle(GstVideoEncoder *encoder, GstVideoCodecFrame *frame)
{
    GstDroidVEnc *self = (GstDroidVEnc *)encoder;
    GstBuffer *packed = self->input ? droid_pack_video(frame->input_buffer, &self->input->info) : NULL;
    if (!packed) {
        gst_video_codec_frame_unref(frame);
        return GST_FLOW_ERROR;
    }
    const gint64 token = gst_util_uint64_scale_round((guint64)frame->system_frame_number + 1,
                                                     G_USEC_PER_SEC, self->fps);
    GstFlowReturn flow = droid_process(&self->codec, packed, token, 0, encoded_video, self);
    gst_buffer_unref(packed);
    gst_video_codec_frame_unref(frame);
    return flow;
}

static GstFlowReturn encoder_finish(GstVideoEncoder *encoder)
{
    GstDroidVEnc *self = (GstDroidVEnc *)encoder;
    return droid_drain(&self->codec, encoded_video, self);
}

static gboolean encoder_flush(GstVideoEncoder *encoder)
{
    GstDroidVEnc *self = (GstDroidVEnc *)encoder;
    gst_clear_buffer(&self->headers);
    return !self->input || droid_flush(&self->codec) || encoder_open(self);
}

static gboolean encoder_stop(GstVideoEncoder *encoder)
{
    GstDroidVEnc *self = (GstDroidVEnc *)encoder;
    droid_close(&self->codec);
    gst_clear_buffer(&self->headers);
    if (self->input)
        gst_video_codec_state_unref(self->input);
    self->input = NULL;
    return TRUE;
}

static void video_bitrate_set(GObject *object, guint property, const GValue *value, GParamSpec *spec)
{
    if (property == 1)
        ((GstDroidVEnc *)object)->bitrate = g_value_get_uint(value);
    else
        G_OBJECT_WARN_INVALID_PROPERTY_ID(object, property, spec);
}

static void video_bitrate_get(GObject *object, guint property, GValue *value, GParamSpec *spec)
{
    if (property == 1)
        g_value_set_uint(value, ((GstDroidVEnc *)object)->bitrate);
    else
        G_OBJECT_WARN_INVALID_PROPERTY_ID(object, property, spec);
}

static void gst_droid_venc_init(GstDroidVEnc *self)
{
    self->codec = (struct droid_session){.fd = -1, .element = GST_ELEMENT(self)};
    self->bitrate = 1500000;
}

static void gst_droid_venc_class_init(GstDroidVEncClass *class)
{
    GstElementClass *element = GST_ELEMENT_CLASS(class);
    GObjectClass *object = G_OBJECT_CLASS(class);
    object->set_property = video_bitrate_set;
    object->get_property = video_bitrate_get;
    g_object_class_install_property(object, 1, g_param_spec_uint("bitrate", "Bitrate",
        "Target bits per second", 1000, G_MAXINT, 1500000,
        G_PARAM_READWRITE | G_PARAM_STATIC_STRINGS | GST_PARAM_MUTABLE_READY));
    gst_element_class_set_static_metadata(element, "Marble video encoder", "Codec/Encoder/Video",
        "Encode via the native Marble codec broker", "Marble Sailfish port");
    gst_element_class_add_static_pad_template(element, &encoder_input);
    gst_element_class_add_static_pad_template(element, &encoder_output);
    class->set_format = encoder_configure;
    class->handle_frame = encoder_handle;
    class->finish = encoder_finish;
    class->flush = encoder_flush;
    class->stop = encoder_stop;
}
