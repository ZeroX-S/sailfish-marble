// SPDX-License-Identifier: MIT
#include "backend.h"

#include <errno.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <libavcodec/avcodec.h>
#include <libavutil/imgutils.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>

struct software {
    AVCodecContext *context;
    AVFrame *frame;
    AVPacket *packet;
    struct SwsContext *scale;
    struct SwrContext *resample;
    AVChannelLayout input_layout;
    int input_rate;
    enum AVSampleFormat input_format;
    codec_emit emit;
    void *user;
    struct codec_msg settings;
    int64_t next_audio_pts;
    bool encode;
    bool audio;
    bool eos;
};

static const struct {
    const char *mime;
    enum AVCodecID id;
} formats[] = {
    {"video/avc", AV_CODEC_ID_H264},
    {"video/hevc", AV_CODEC_ID_HEVC},
    {"video/x-vnd.on2.vp9", AV_CODEC_ID_VP9},
    {"video/x-vnd.on2.vp8", AV_CODEC_ID_VP8},
    {"video/av01", AV_CODEC_ID_AV1},
    {"video/mp4v-es", AV_CODEC_ID_MPEG4},
    {"video/mpeg2", AV_CODEC_ID_MPEG2VIDEO},
    {"video/3gpp", AV_CODEC_ID_H263},
    {"audio/mp4a-latm", AV_CODEC_ID_AAC},
    {"audio/mpeg", AV_CODEC_ID_MP3},
    {"audio/opus", AV_CODEC_ID_OPUS},
    {"audio/vorbis", AV_CODEC_ID_VORBIS},
    {"audio/flac", AV_CODEC_ID_FLAC},
    {"audio/3gpp", AV_CODEC_ID_AMR_NB},
    {"audio/amr-wb", AV_CODEC_ID_AMR_WB},
};

static const AVCodec *find_codec(const struct codec_msg *msg)
{
    for (size_t i = 0; i < sizeof formats / sizeof formats[0]; i++) {
        if (strcmp(msg->mime, formats[i].mime))
            continue;
        if (!(msg->flags & CODEC_ENCODE))
            return avcodec_find_decoder(formats[i].id);
        if (formats[i].id == AV_CODEC_ID_VP9)
            return avcodec_find_encoder_by_name("libvpx-vp9");
        return avcodec_find_encoder(formats[i].id);
    }
    return NULL;
}

int software_available(const struct codec_msg *msg)
{
    return find_codec(msg) != NULL;
}

// Android MediaCodec receives an MPEG-4 ES descriptor, while FFmpeg's
// AAC decoder expects the AudioSpecificConfig inside DecoderSpecificInfo.
static bool descriptor(const uint8_t **data, size_t *size, uint8_t tag)
{
    if (*size < 2 || **data != tag)
        return false;
    (*data)++;
    (*size)--;
    size_t length = 0;
    for (unsigned int i = 0; i < 4 && *size; i++) {
        uint8_t part = *(*data)++;
        (*size)--;
        length = (length << 7) | (part & 127);
        if (!(part & 128)) {
            if (length > *size)
                return false;
            *size = length;
            return true;
        }
    }
    return false;
}

static bool aac_config(const void **config, size_t *size)
{
    const uint8_t *data = *config;
    if (*size < 2)
        return false;
    if (data[0] != 3)
        return true;
    if (!descriptor(&data, size, 3) || *size < 3)
        return false;
    uint8_t flags = data[2];
    size_t skip = 3 + (flags & 128 ? 2 : 0);
    if ((flags & 64) && skip < *size)
        skip += (size_t)data[skip] + 1;
    if (flags & 32)
        skip += 2;
    if (*size < skip)
        return false;
    data += skip;
    *size -= skip;
    if (!descriptor(&data, size, 4) || *size < 13)
        return false;
    data += 13;
    *size -= 13;
    if (!descriptor(&data, size, 5) || *size < 2)
        return false;
    *config = data;
    return true;
}

static int64_t output_pts(int64_t value, AVRational base)
{
    return value == AV_NOPTS_VALUE ? 0 : av_rescale_q(value, base, AV_TIME_BASE_Q);
}

static int emit_video(struct software *s)
{
    AVFrame *f = s->frame;
    struct codec_msg msg = {.width = f->width, .height = f->height,
                            .format = MARBLE_I420, .pts = output_pts(f->pts, AV_TIME_BASE_Q)};
    int length = av_image_get_buffer_size(AV_PIX_FMT_YUV420P, f->width, f->height, 1);
    if (length < 0 || length > (int)CODEC_MAX_DATA)
        return -EOVERFLOW;
    msg.size = (uint32_t)length;
    uint8_t *data = av_malloc((size_t)length);
    if (!data)
        return -ENOMEM;
    uint8_t *planes[4];
    int strides[4];
    av_image_fill_arrays(planes, strides, data, AV_PIX_FMT_YUV420P, f->width, f->height, 1);
    s->scale = sws_getCachedContext(s->scale, f->width, f->height, (enum AVPixelFormat)f->format,
                                   f->width, f->height, AV_PIX_FMT_YUV420P,
                                   SWS_BILINEAR, NULL, NULL, NULL);
    int result = s->scale ?
        sws_scale(s->scale, (const uint8_t *const *)f->data, f->linesize, 0, f->height,
                  planes, strides) : -ENOMEM;
    if (result == f->height)
        result = s->emit(s->user, &msg, data);
    else if (result >= 0)
        result = -EIO;
    av_free(data);
    return result;
}

static void reset_resampler(struct software *s)
{
    swr_free(&s->resample);
    av_channel_layout_uninit(&s->input_layout);
}

static int prepare_resampler(struct software *s, const AVFrame *f)
{
    if (s->resample && s->input_rate == f->sample_rate && s->input_format == f->format &&
        av_channel_layout_compare(&s->input_layout, &f->ch_layout) == 0)
        return 0;

    reset_resampler(s);
    int result = av_channel_layout_copy(&s->input_layout, &f->ch_layout);
    if (result >= 0)
        result = swr_alloc_set_opts2(&s->resample, &f->ch_layout, AV_SAMPLE_FMT_S16,
                                     f->sample_rate, &f->ch_layout, f->format, f->sample_rate,
                                     0, NULL);
    if (result >= 0)
        result = swr_init(s->resample);
    if (result < 0) {
        reset_resampler(s);
        return result;
    }
    s->input_rate = f->sample_rate;
    s->input_format = f->format;
    return 0;
}

static int emit_audio(struct software *s)
{
    AVFrame *f = s->frame;
    if (f->ch_layout.nb_channels < 1 || f->ch_layout.nb_channels > 8 ||
        f->sample_rate < 1 || f->nb_samples < 1 || f->nb_samples > 32768)
        return -EINVAL;

    int result = prepare_resampler(s, f);
    if (result < 0)
        return result;
    unsigned int sample_bytes = 2 * (unsigned int)f->ch_layout.nb_channels;
    uint8_t *samples = av_malloc((size_t)sample_bytes * f->nb_samples);
    if (!samples)
        return -ENOMEM;
    uint8_t *out[] = {samples};
    result = swr_convert(s->resample, out, f->nb_samples,
                         (const uint8_t **)f->extended_data, f->nb_samples);
    if (result > 0) {
        struct codec_msg msg = {.rate = f->sample_rate, .channels = f->ch_layout.nb_channels,
                                .size = sample_bytes * result,
                                .pts = output_pts(f->pts, AV_TIME_BASE_Q)};
        result = s->emit(s->user, &msg, samples);
    }
    av_free(samples);
    return result;
}

static int software_pull(void *state)
{
    struct software *s = state;
    while (!s->eos) {
        int result;
        if (s->encode) {
            AVPacket *p = s->packet;
            result = avcodec_receive_packet(s->context, p);
            if (!result) {
                struct codec_msg msg = {.size = (uint32_t)p->size,
                    .pts = output_pts(p->pts, s->context->time_base),
                    .dts = output_pts(p->dts, s->context->time_base),
                    .flags = p->flags & AV_PKT_FLAG_KEY ? CODEC_KEY : 0};
                result = p->size > 0 ? s->emit(s->user, &msg, p->data) : 0;
                av_packet_unref(p);
            }
        } else {
            result = avcodec_receive_frame(s->context, s->frame);
            if (!result) {
                result = s->audio ? emit_audio(s) : emit_video(s);
                av_frame_unref(s->frame);
            }
        }
        if (result == AVERROR(EAGAIN))
            return 0;
        if (result == AVERROR_EOF) {
            s->eos = true;
            const struct codec_msg eos = {.flags = CODEC_EOS};
            return s->emit(s->user, &eos, NULL);
        }
        if (result < 0)
            return result;
    }
    return 0;
}

static int encode_audio(struct software *s, const struct codec_msg *msg, const void *data)
{
    AVCodecContext *c = s->context;
    unsigned int sample_bytes = 2 * (unsigned int)c->ch_layout.nb_channels;
    if (!msg->size || msg->size % sample_bytes)
        return -EINVAL;
    AVFrame *f = s->frame;
    f->format = c->sample_fmt;
    f->sample_rate = c->sample_rate;
    f->nb_samples = (int)(msg->size / sample_bytes);
    if (c->frame_size && f->nb_samples > c->frame_size)
        return -EINVAL;
    int result = av_channel_layout_copy(&f->ch_layout, &c->ch_layout);
    if (!result)
        result = av_frame_get_buffer(f, 0);
    if (result < 0)
        return result;

    if (!s->resample) {
        result = swr_alloc_set_opts2(&s->resample, &c->ch_layout, c->sample_fmt,
                                     c->sample_rate, &c->ch_layout, AV_SAMPLE_FMT_S16,
                                     c->sample_rate, 0, NULL);
        if (result < 0 || (result = swr_init(s->resample)) < 0) {
            swr_free(&s->resample);
            return result;
        }
    }
    const uint8_t *in[] = {data};
    result = swr_convert(s->resample, f->extended_data, f->nb_samples, in, f->nb_samples);
    if (result != f->nb_samples)
        return result < 0 ? result : -EIO;
    f->pts = msg->pts > 0 ? av_rescale_q(msg->pts, AV_TIME_BASE_Q, c->time_base) : 0;
    if (f->pts < s->next_audio_pts)
        f->pts = s->next_audio_pts;
    s->next_audio_pts = f->pts + f->nb_samples;
    return avcodec_send_frame(c, f);
}

static int encode_video(struct software *s, const struct codec_msg *msg, const void *data)
{
    AVCodecContext *c = s->context;
    AVFrame *f = s->frame;
    f->format = c->pix_fmt;
    f->width = c->width;
    f->height = c->height;
    int width = s->settings.stride > 0 ? s->settings.stride : f->width;
    int height = s->settings.slice > 0 ? s->settings.slice : f->height;
    if (width < f->width || height < f->height || width > 8192 || height > 8192)
        return -EINVAL;
    enum AVPixelFormat input = s->settings.format == MARBLE_NV12 ? AV_PIX_FMT_NV12 : AV_PIX_FMT_YUV420P;
    int size = av_image_get_buffer_size(input, width, height, 1);
    if (size < 0 || (uint32_t)size > msg->size)
        return -EINVAL;
    int result = av_frame_get_buffer(f, 0);
    if (result < 0)
        return result;
    uint8_t *planes[4];
    int strides[4];
    av_image_fill_arrays(planes, strides, data, input, width, height, 1);
    s->scale = sws_getCachedContext(s->scale, f->width, f->height, input, f->width, f->height,
                                   c->pix_fmt, SWS_BILINEAR, NULL, NULL, NULL);
    if (!s->scale)
        return -ENOMEM;
    if (sws_scale(s->scale, (const uint8_t *const *)planes, strides, 0, f->height,
                  f->data, f->linesize) != f->height)
        return -EIO;
    f->pts = av_rescale_q(msg->pts, AV_TIME_BASE_Q, c->time_base);
    return avcodec_send_frame(c, f);
}

static int software_push(void *state, const struct codec_msg *msg, const void *data)
{
    struct software *s = state;
    int result;
    if (s->encode) {
        result = s->audio ? encode_audio(s, msg, data) : encode_video(s, msg, data);
        av_frame_unref(s->frame);
    } else {
        result = av_new_packet(s->packet, (int)msg->size);
        if (result < 0)
            return result;
        memcpy(s->packet->data, data, msg->size);
        s->packet->pts = msg->pts;
        s->packet->dts = AV_NOPTS_VALUE;
        if (msg->flags & CODEC_KEY)
            s->packet->flags |= AV_PKT_FLAG_KEY;
        result = avcodec_send_packet(s->context, s->packet);
        av_packet_unref(s->packet);
    }
    return result < 0 ? result : software_pull(s);
}

static int software_drain(void *state)
{
    struct software *s = state;
    int result = s->encode ? avcodec_send_frame(s->context, NULL)
                           : avcodec_send_packet(s->context, NULL);
    return result < 0 && result != AVERROR_EOF ? result : software_pull(s);
}

static int reset_software(void *state)
{
    struct software *s = state;
    if (s->encode && !(s->context->codec->capabilities & AV_CODEC_CAP_ENCODER_FLUSH))
        return -ENOTSUP;
    avcodec_flush_buffers(s->context);
    reset_resampler(s);
    s->next_audio_pts = 0;
    s->eos = false;
    return 0;
}

static void destroy_software(void *state)
{
    struct software *s = state;
    avcodec_free_context(&s->context);
    av_frame_free(&s->frame);
    av_packet_free(&s->packet);
    sws_freeContext(s->scale);
    reset_resampler(s);
    free(s);
}

int software_open(struct backend *backend, const struct codec_msg *msg, const void *data,
                  codec_emit emit, void *user)
{
    const AVCodec *codec = find_codec(msg);
    if (!codec)
        return -ENOTSUP;
    struct software *s = calloc(1, sizeof *s);
    if (!s)
        return -ENOMEM;
    s->audio = codec->type == AVMEDIA_TYPE_AUDIO;
    s->encode = msg->flags & CODEC_ENCODE;
    s->emit = emit;
    s->user = user;
    s->settings = *msg;
    s->context = avcodec_alloc_context3(codec);
    s->frame = av_frame_alloc();
    s->packet = av_packet_alloc();
    int result = -ENOMEM;
    if (!s->context || !s->frame || !s->packet)
        goto failed;
    AVCodecContext *c = s->context;
    c->thread_count = 2;
    c->pkt_timebase = AV_TIME_BASE_Q;
    c->max_pixels = 48 * 1024 * 1024;
    if (s->audio) {
        c->sample_rate = msg->rate;
        av_channel_layout_default(&c->ch_layout, msg->channels);
    } else {
        c->width = msg->width;
        c->height = msg->height;
    }
    if (msg->size) {
        size_t size = msg->size;
        if (codec->id == AV_CODEC_ID_AAC && !s->encode && !aac_config(&data, &size)) {
            result = -EINVAL;
            goto failed;
        }
        c->extradata = av_mallocz(size + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!c->extradata)
            goto failed;
        memcpy(c->extradata, data, size);
        c->extradata_size = (int)size;
    }
    if (s->encode) {
        c->bit_rate = msg->bitrate > 0 ? msg->bitrate : (s->audio ? 128000 : 1500000);
        c->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
        if (s->audio) {
            c->time_base = (AVRational){1, c->sample_rate};
            const enum AVSampleFormat *samples = NULL;
            result = avcodec_get_supported_config(c, codec, AV_CODEC_CONFIG_SAMPLE_FORMAT, 0,
                                                  (const void **)&samples, NULL);
            if (result < 0 || !samples) {
                result = -ENOTSUP;
                goto failed;
            }
            c->sample_fmt = samples[0];
        } else {
            c->pix_fmt = AV_PIX_FMT_YUV420P;
            c->time_base = (AVRational){1, msg->fps > 0 ? msg->fps : 30};
            c->framerate = av_inv_q(c->time_base);
            c->gop_size = c->time_base.den;
            if (codec->id == AV_CODEC_ID_VP9) {
                av_opt_set(c->priv_data, "deadline", "realtime", 0);
                av_opt_set(c->priv_data, "lag-in-frames", "0", 0);
            }
        }
    }
    result = avcodec_open2(c, codec, NULL);
    if (result < 0)
        goto failed;
    if (s->encode && c->extradata_size > 0) {
        struct codec_msg config = {.flags = CODEC_CONFIG, .size = (uint32_t)c->extradata_size};
        result = emit(user, &config, c->extradata);
        if (result < 0)
            goto failed;
    }
    *backend = (struct backend){s, software_push, software_pull, software_drain,
                                reset_software, NULL, destroy_software};
    return 0;

failed:
    destroy_software(s);
    return result;
}
