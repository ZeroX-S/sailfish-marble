/* Verify resampler lifetime and S16 output using the release FFmpeg libraries. */
#include "../device/peripherals/media/droidmedia/codec/software.c"

#include <assert.h>
#include <stdio.h>

static unsigned inits, frees;

int __real_swr_init(struct SwrContext *context);
void __real_swr_free(struct SwrContext **context);

int __wrap_swr_init(struct SwrContext *context)
{
    inits++;
    return __real_swr_init(context);
}

void __wrap_swr_free(struct SwrContext **context)
{
    if (*context)
        frees++;
    __real_swr_free(context);
}

static int check_audio(void *user, const struct codec_msg *msg, const void *data)
{
    const AVFrame *frame = user;
    assert(msg->rate == frame->sample_rate);
    assert(msg->channels == frame->ch_layout.nb_channels);
    assert(msg->size == sizeof(int16_t) * msg->channels * (unsigned)frame->nb_samples);
    const int16_t *samples = data;
    for (size_t i = 0; i < msg->size / sizeof(*samples); i++)
        assert(samples[i] == 0);
    return 0;
}

static void samples(struct software *state, const AVChannelLayout *layout,
                    int rate, enum AVSampleFormat format)
{
    AVFrame *frame = state->frame;
    av_frame_unref(frame);
    assert(av_channel_layout_copy(&frame->ch_layout, layout) == 0);
    frame->sample_rate = rate;
    frame->format = format;
    frame->nb_samples = 32;
    assert(av_frame_get_buffer(frame, 0) == 0);
    assert(av_samples_set_silence(frame->extended_data, 0, frame->nb_samples,
                                  layout->nb_channels, format) == 0);
    assert(emit_audio(state) == 0);
}

int main(void)
{
    const AVChannelLayout surround = AV_CHANNEL_LAYOUT_2POINT1;
    const AVChannelLayout alternate = AV_CHANNEL_LAYOUT_2_1;
    struct software *state = calloc(1, sizeof *state);
    assert(state);
    state->frame = av_frame_alloc();
    assert(state->frame);
    state->user = state->frame;
    state->emit = check_audio;

    samples(state, &surround, 48000, AV_SAMPLE_FMT_FLTP);
    samples(state, &surround, 48000, AV_SAMPLE_FMT_FLTP);
    assert(inits == 1 && frees == 0);
    samples(state, &surround, 44100, AV_SAMPLE_FMT_FLTP);
    assert(inits == 2 && frees == 1);
    samples(state, &alternate, 44100, AV_SAMPLE_FMT_FLTP);
    assert(inits == 3 && frees == 2);
    samples(state, &alternate, 44100, AV_SAMPLE_FMT_S16);
    assert(inits == 4 && frees == 3);
    destroy_software(state);
    assert(inits == frees);
    printf("resampler=passed frames=5 inits=%u frees=%u\n", inits, frees);
    return 0;
}
