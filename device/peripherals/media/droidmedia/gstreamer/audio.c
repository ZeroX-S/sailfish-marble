// SPDX-License-Identifier: LGPL-2.1-or-later
#include "native.h"

#include <gst/audio/gstaudiodecoder.h>
#include <gst/audio/gstaudioencoder.h>

typedef struct {
    GstAudioDecoder parent;
    struct droid_session codec;
    GstAudioInfo output;
} GstDroidADec;

typedef GstAudioDecoderClass GstDroidADecClass;
G_DEFINE_TYPE(GstDroidADec, gst_droid_adec, GST_TYPE_AUDIO_DECODER)

static GstStaticPadTemplate decoder_input = GST_STATIC_PAD_TEMPLATE(
    "sink", GST_PAD_SINK, GST_PAD_ALWAYS, GST_STATIC_CAPS(
        DROID_AAC ";audio/mpeg,mpegversion=(int)4,stream-format=(string)adts;"
        "audio/mpeg,mpegversion=(int)1,layer=(int)3,parsed=(boolean)true;"
        "audio/x-opus;audio/x-vorbis;audio/x-flac,framed=(boolean)true"));
static GstStaticPadTemplate decoder_output = GST_STATIC_PAD_TEMPLATE(
    "src", GST_PAD_SRC, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_AUDIO_RAW));

static gboolean decoder_configure(GstAudioDecoder *decoder, GstCaps *input)
{
    GstDroidADec *self = (GstDroidADec *)decoder;
    const GstStructure *caps = gst_caps_get_structure(input, 0);
    struct codec_msg request = {0};
    gst_structure_get_int(caps, "rate", &request.rate);
    gst_structure_get_int(caps, "channels", &request.channels);
    GstBuffer *config = droid_caps_config(caps);
    const gboolean result = droid_open(&self->codec, &request, droid_caps_mime(caps), config);
    gst_clear_buffer(&config);
    gst_audio_info_init(&self->output);
    return result;
}

static GstFlowReturn decoded_audio(gpointer instance, const struct codec_msg *msg, GstBuffer *samples)
{
    GstDroidADec *self = instance;
    GstAudioDecoder *decoder = &self->parent;
    if (msg->rate < 1 || msg->channels < 1 || msg->channels > 8 ||
        msg->size % ((guint)msg->channels * 2))
        return GST_FLOW_ERROR;
    if (self->output.rate != msg->rate || self->output.channels != msg->channels) {
        gst_audio_info_set_format(&self->output, GST_AUDIO_FORMAT_S16LE,
                                  msg->rate, msg->channels, NULL);
        if (!gst_audio_decoder_set_output_format(decoder, &self->output))
            return GST_FLOW_NOT_NEGOTIATED;
    }
    return gst_audio_decoder_finish_frame(decoder, gst_buffer_ref(samples), 1);
}

static GstFlowReturn decoder_handle(GstAudioDecoder *decoder, GstBuffer *input)
{
    GstDroidADec *self = (GstDroidADec *)decoder;
    if (!input)
        return droid_drain(&self->codec, decoded_audio, self);
    if (GST_BUFFER_FLAG_IS_SET(input, GST_BUFFER_FLAG_HEADER))
        return gst_audio_decoder_finish_frame(decoder, NULL, 1);
    const gint64 pts = GST_BUFFER_PTS_IS_VALID(input) ? GST_BUFFER_PTS(input) / GST_USECOND : 0;
    return droid_process(&self->codec, input, pts, 0, decoded_audio, self);
}

static void decoder_flush(GstAudioDecoder *decoder, gboolean hard)
{
    GstDroidADec *self = (GstDroidADec *)decoder;
    (void)hard;
    if (!droid_flush(&self->codec))
        droid_close(&self->codec);
}

static gboolean decoder_stop(GstAudioDecoder *decoder)
{
    droid_close(&((GstDroidADec *)decoder)->codec);
    return TRUE;
}

static void gst_droid_adec_init(GstDroidADec *self)
{
    self->codec = (struct droid_session){.fd = -1, .element = GST_ELEMENT(self)};
    gst_audio_decoder_set_needs_format(&self->parent, TRUE);
    gst_audio_decoder_set_drainable(&self->parent, TRUE);
}

static void gst_droid_adec_class_init(GstDroidADecClass *class)
{
    GstElementClass *element = GST_ELEMENT_CLASS(class);
    gst_element_class_set_static_metadata(element, "Marble audio decoder", "Codec/Decoder/Audio",
        "Decode via the native Marble codec broker", "Marble Sailfish port");
    gst_element_class_add_static_pad_template(element, &decoder_input);
    gst_element_class_add_static_pad_template(element, &decoder_output);
    class->set_format = decoder_configure;
    class->handle_frame = decoder_handle;
    class->flush = decoder_flush;
    class->stop = decoder_stop;
}

typedef struct {
    GstAudioEncoder parent;
    struct droid_session codec;
    GstAudioInfo input;
    gboolean configured;
    guint bitrate;
} GstDroidAEnc;

typedef GstAudioEncoderClass GstDroidAEncClass;
G_DEFINE_TYPE(GstDroidAEnc, gst_droid_aenc, GST_TYPE_AUDIO_ENCODER)

#define AAC_FRAME_SAMPLES 1024

static GstStaticPadTemplate encoder_input = GST_STATIC_PAD_TEMPLATE(
    "sink", GST_PAD_SINK, GST_PAD_ALWAYS,
    GST_STATIC_CAPS("audio/x-raw,format=(string)S16LE,layout=(string)interleaved,"
                    "rate=(int){7350,8000,11025,12000,16000,22050,24000,32000,44100,48000,64000,88200,96000},"
                    "channels=(int)[1,2]"));
static GstStaticPadTemplate encoder_output = GST_STATIC_PAD_TEMPLATE(
    "src", GST_PAD_SRC, GST_PAD_ALWAYS, GST_STATIC_CAPS(DROID_AAC));

static GstFlowReturn encoded_audio(gpointer instance, const struct codec_msg *msg, GstBuffer *packet)
{
    GstDroidAEnc *self = instance;
    GstAudioEncoder *encoder = &self->parent;
    if (!(msg->flags & CODEC_CONFIG))
        return gst_audio_encoder_finish_frame(encoder, gst_buffer_ref(packet), AAC_FRAME_SAMPLES);

    GstCaps *caps = gst_caps_new_simple("audio/mpeg", "mpegversion", G_TYPE_INT, 4,
        "stream-format", G_TYPE_STRING, "raw", "rate", G_TYPE_INT, self->input.rate,
        "channels", G_TYPE_INT, self->input.channels, "codec_data", GST_TYPE_BUFFER, packet, NULL);
    self->configured = gst_audio_encoder_set_output_format(encoder, caps);
    gst_caps_unref(caps);
    return self->configured ? GST_FLOW_OK : GST_FLOW_NOT_NEGOTIATED;
}

static gboolean encoder_open(GstDroidAEnc *self)
{
    struct codec_msg request = {.flags = CODEC_ENCODE, .rate = self->input.rate,
                                .channels = self->input.channels, .bitrate = self->bitrate};
    self->configured = FALSE;
    return droid_open(&self->codec, &request, "audio/mp4a-latm", NULL) &&
           droid_receive(&self->codec, encoded_audio, self, FALSE) == GST_FLOW_OK && self->configured;
}

static gboolean encoder_configure(GstAudioEncoder *encoder, GstAudioInfo *input)
{
    GstDroidAEnc *self = (GstDroidAEnc *)encoder;
    self->input = *input;
    gst_audio_encoder_set_frame_samples_min(encoder, AAC_FRAME_SAMPLES);
    gst_audio_encoder_set_frame_samples_max(encoder, AAC_FRAME_SAMPLES);
    gst_audio_encoder_set_frame_max(encoder, 1);
    return encoder_open(self);
}

static GstFlowReturn encoder_handle(GstAudioEncoder *encoder, GstBuffer *input)
{
    GstDroidAEnc *self = (GstDroidAEnc *)encoder;
    if (!self->configured)
        return input ? GST_FLOW_NOT_NEGOTIATED : GST_FLOW_OK;
    if (!input)
        return droid_drain(&self->codec, encoded_audio, self);
    const gint64 pts = GST_BUFFER_PTS_IS_VALID(input) ? GST_BUFFER_PTS(input) / GST_USECOND : 0;
    return droid_process(&self->codec, input, pts, 0, encoded_audio, self);
}

static void encoder_flush(GstAudioEncoder *encoder)
{
    GstDroidAEnc *self = (GstDroidAEnc *)encoder;
    if (self->codec.fd >= 0 && !droid_flush(&self->codec) && !encoder_open(self))
        droid_close(&self->codec);
}

static gboolean encoder_stop(GstAudioEncoder *encoder)
{
    GstDroidAEnc *self = (GstDroidAEnc *)encoder;
    self->configured = FALSE;
    droid_close(&self->codec);
    return TRUE;
}

static void audio_bitrate_set(GObject *object, guint property, const GValue *value, GParamSpec *spec)
{
    if (property == 1)
        ((GstDroidAEnc *)object)->bitrate = g_value_get_uint(value);
    else
        G_OBJECT_WARN_INVALID_PROPERTY_ID(object, property, spec);
}

static void audio_bitrate_get(GObject *object, guint property, GValue *value, GParamSpec *spec)
{
    if (property == 1)
        g_value_set_uint(value, ((GstDroidAEnc *)object)->bitrate);
    else
        G_OBJECT_WARN_INVALID_PROPERTY_ID(object, property, spec);
}

static void gst_droid_aenc_init(GstDroidAEnc *self)
{
    self->codec = (struct droid_session){.fd = -1, .element = GST_ELEMENT(self)};
    self->bitrate = 128000;
}

static void gst_droid_aenc_class_init(GstDroidAEncClass *class)
{
    GstElementClass *element = GST_ELEMENT_CLASS(class);
    GObjectClass *object = G_OBJECT_CLASS(class);
    object->set_property = audio_bitrate_set;
    object->get_property = audio_bitrate_get;
    g_object_class_install_property(object, 1, g_param_spec_uint("bitrate", "Bitrate",
        "Target bits per second", 8000, 512000, 128000,
        G_PARAM_READWRITE | G_PARAM_STATIC_STRINGS | GST_PARAM_MUTABLE_READY));
    gst_element_class_set_static_metadata(element, "Marble AAC encoder", "Codec/Encoder/Audio",
        "Encode AAC via the native Marble codec broker", "Marble Sailfish port");
    gst_element_class_add_static_pad_template(element, &encoder_input);
    gst_element_class_add_static_pad_template(element, &encoder_output);
    class->set_format = encoder_configure;
    class->handle_frame = encoder_handle;
    class->flush = encoder_flush;
    class->stop = encoder_stop;
}
