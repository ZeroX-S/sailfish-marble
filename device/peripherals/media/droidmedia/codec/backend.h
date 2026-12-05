// SPDX-License-Identifier: MIT
#ifndef MARBLE_CODEC_BACKEND_H
#define MARBLE_CODEC_BACKEND_H

#include "wire.h"

enum { MARBLE_I420 = 19, MARBLE_NV12 = 21 };
typedef int (*codec_emit)(void *user, const struct codec_msg *msg, const void *data);

struct backend {
    void *instance;
    int (*push)(void *, const struct codec_msg *, const void *);
    int (*pull)(void *);
    int (*drain)(void *);
    int (*flush)(void *);
    int (*bitrate)(void *, int);
    void (*destroy)(void *);
};

int software_available(const struct codec_msg *);
int software_open(struct backend *, const struct codec_msg *, const void *, codec_emit, void *);
int hardware_available(const struct codec_msg *);
int hardware_open(struct backend *, const struct codec_msg *, const void *, codec_emit, void *);

#endif
