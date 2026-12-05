// SPDX-License-Identifier: MIT
#ifndef MARBLE_CODEC_WIRE_H
#define MARBLE_CODEC_WIRE_H

#include <stddef.h>
#include <stdint.h>

#define CODEC_SOCKET "/run/marble-droidmedia/codec"
#define CODEC_MAGIC UINT32_C(0x4d444301)
#define CODEC_MAX_DATA (64U * 1024 * 1024)

enum codec_op { CODEC_QUERY = 1, CODEC_OPEN, CODEC_PUSH, CODEC_PULL, CODEC_FLUSH,
                CODEC_DRAIN, CODEC_BITRATE };
enum codec_flag { CODEC_ENCODE = 1, CODEC_KEY = 2, CODEC_CONFIG = 4, CODEC_EOS = 8 };
struct codec_msg {
    uint32_t magic, op, flags, size;
    int32_t status, width, height, rate, channels, bitrate, fps, format, stride, slice;
    int64_t pts, dts;
    char mime[48];
};

int codec_connect(void);
int codec_send(int sock, const struct codec_msg *msg, int fd);
int codec_recv(int sock, struct codec_msg *msg, int *fd);
int codec_memfd(const void *data, size_t size);
int codec_exchange(int sock, struct codec_msg *msg, int input, int *output);

#endif
