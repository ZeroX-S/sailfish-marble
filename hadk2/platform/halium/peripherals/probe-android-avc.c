// SPDX-License-Identifier: GPL-2.0-only
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>
#include <media/NdkMediaMuxer.h>

#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum {
    width = 1280,
    height = 960,
    frames = 14,
    frame_size = width * height * 3 / 2,
    color_flexible_yuv420 = 0x7f420888,
};

static int64_t now_us(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

static void test_pattern(uint8_t *data)
{
    static const uint8_t levels[] = { 235, 210, 170, 145, 106, 81, 41, 16 };
    for (unsigned int position = 0; position < width * height; position++)
        data[position] = levels[(position % width) / (width / 8)];
    memset(data + width * height, 128, width * height / 2);
}

static AMediaMuxer *open_mp4(const char *path)
{
    int fd = open(path, O_RDWR | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0)
        return NULL;
    struct stat metadata;
    AMediaMuxer *muxer = NULL;
    if (fstat(fd, &metadata) == 0 && S_ISREG(metadata.st_mode) && metadata.st_size == 0)
        muxer = AMediaMuxer_new(fd, AMEDIAMUXER_OUTPUT_FORMAT_MPEG_4);
    close(fd);
    return muxer;
}

int main(int argc, char **argv)
{
    if ((argc != 2 && argc != 3) ||
        (strcmp(argv[1], "--bars") && strcmp(argv[1], "--stdin")))
        return 2;
    const int live_source = !strcmp(argv[1], "--stdin");
    AMediaMuxer *muxer = argc == 3 ? open_mp4(argv[2]) : NULL;
    if (argc == 3 && !muxer) {
        fprintf(stderr, "marble_ndk_avc=blocked|stage=mp4-open\n");
        return 1;
    }
    AMediaCodec *codec = AMediaCodec_createCodecByName("c2.android.avc.encoder");
    if (!codec) {
        if (muxer)
            AMediaMuxer_delete(muxer);
        return 1;
    }
    AMediaFormat *format = AMediaFormat_new();
    AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, "video/avc");
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_WIDTH, width);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_HEIGHT, height);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_FRAME_RATE, 30);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BIT_RATE, 2000000);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, 1);
    AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_FORMAT, color_flexible_yuv420);
    media_status_t status = AMediaCodec_configure(codec, format, NULL, NULL,
        AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
    AMediaFormat_delete(format);
    if (status != AMEDIA_OK) {
        fprintf(stderr, "marble_ndk_avc=blocked|stage=configure|status=%d\n", status);
        AMediaCodec_delete(codec);
        if (muxer)
            AMediaMuxer_delete(muxer);
        return 1;
    }
    status = AMediaCodec_start(codec);
    if (status != AMEDIA_OK) {
        fprintf(stderr, "marble_ndk_avc=blocked|stage=start|status=%d\n", status);
        AMediaCodec_delete(codec);
        if (muxer)
            AMediaMuxer_delete(muxer);
        return 1;
    }

    unsigned int submitted = 0, encoded = 0, keyframes = 0, config = 0;
    int sent_eos = 0, got_eos = 0;
    ssize_t track = -1;
    int muxer_started = 0;
    const int64_t deadline = now_us() + 8000000;
    while (!got_eos && now_us() < deadline) {
        if (!sent_eos) {
            ssize_t index = AMediaCodec_dequeueInputBuffer(codec, 10000);
            if (index >= 0) {
                if (submitted == frames) {
                    status = AMediaCodec_queueInputBuffer(codec, index, 0, 0,
                        (uint64_t)submitted * 33333, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
                    sent_eos = 1;
                } else {
                    size_t capacity = 0;
                    uint8_t *buffer = AMediaCodec_getInputBuffer(codec, index, &capacity);
                    if (!buffer || capacity < frame_size)
                        break;
                    if (live_source) {
                        if (fread(buffer, 1, frame_size, stdin) != frame_size)
                            break;
                    } else {
                        test_pattern(buffer);
                    }
                    status = AMediaCodec_queueInputBuffer(codec, index, 0, frame_size,
                        (uint64_t)submitted * 33333, 0);
                    submitted++;
                }
                if (status != AMEDIA_OK)
                    break;
            }
        }
        AMediaCodecBufferInfo info = {0};
        ssize_t index = AMediaCodec_dequeueOutputBuffer(codec, &info, 10000);
        if (index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
            AMediaFormat *output = AMediaCodec_getOutputFormat(codec);
            void *bytes = NULL;
            size_t size = 0;
            if (output) {
                if (AMediaFormat_getBuffer(output, "csd-0", &bytes, &size) && size > 0)
                    config++;
                if (muxer && !muxer_started) {
                    track = AMediaMuxer_addTrack(muxer, output);
                    if (track >= 0)
                        status = AMediaMuxer_start(muxer);
                    else
                        status = AMEDIA_ERROR_INVALID_OPERATION;
                    muxer_started = status == AMEDIA_OK;
                }
                AMediaFormat_delete(output);
                if (status != AMEDIA_OK)
                    break;
            }
        }
        if (index < 0)
            continue;
        if (info.size > 0) {
            if (info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG) {
                config++;
            } else {
                if (muxer) {
                    size_t capacity = 0;
                    uint8_t *buffer = AMediaCodec_getOutputBuffer(codec, index, &capacity);
                    if (!muxer_started || !buffer || info.offset < 0)
                        status = AMEDIA_ERROR_INVALID_OPERATION;
                    else
                        status = AMediaMuxer_writeSampleData(muxer, (size_t)track, buffer, &info);
                }
                encoded++;
                if (info.flags & AMEDIACODEC_BUFFER_FLAG_KEY_FRAME)
                    keyframes++;
            }
        }
        got_eos = (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0;
        AMediaCodec_releaseOutputBuffer(codec, index, false);
        if (status != AMEDIA_OK)
            break;
    }
    int muxed = 0;
    if (muxer) {
        muxed = muxer_started && AMediaMuxer_stop(muxer) == AMEDIA_OK;
        AMediaMuxer_delete(muxer);
    }
    const int ready = status == AMEDIA_OK && submitted == frames &&
        encoded == frames && keyframes && config && got_eos && (argc == 2 || muxed);
    printf("marble_ndk_avc=%s|source=%s|submitted=%u|encoded=%u|keyframes=%u|config=%u|eos=%d|status=%d|mp4=%d\n",
        ready ? "ready" : "blocked", live_source ? "camera-pipe" : "fixture",
        submitted, encoded, keyframes, config, got_eos, status, muxed);
    AMediaCodec_stop(codec);
    AMediaCodec_delete(codec);
    return ready ? 0 : 1;
}
