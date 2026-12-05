// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include "backend.h"

#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <unistd.h>

#define MAX_QUEUE 64
#define MAX_QUEUED_BYTES (128U * 1024 * 1024)

struct result {
    struct codec_msg msg;
    int fd;
};

struct session {
    struct backend backend;
    struct result results[MAX_QUEUE];
    unsigned int head, count, bytes;
    bool hardware;
    bool software_only;
};

static int emit(void *opaque, const struct codec_msg *msg, const void *data)
{
    struct session *s = opaque;
    if (s->count == MAX_QUEUE || msg->size > MAX_QUEUED_BYTES - s->bytes)
        return -ENOBUFS;
    int fd = msg->size ? codec_memfd(data, msg->size) : -1;
    if (msg->size && fd < 0)
        return fd;
    unsigned int pos = (s->head + s->count) % MAX_QUEUE;
    s->results[pos] = (struct result){.msg = *msg, .fd = fd};
    s->bytes += msg->size;
    s->count++;
    return 0;
}

static struct result pop(struct session *s)
{
    struct result r = s->results[s->head];
    s->head = (s->head + 1) % MAX_QUEUE;
    s->count--;
    s->bytes -= r.msg.size;
    return r;
}

static void discard(struct session *s)
{
    while (s->count) {
        struct result r = pop(s);
        if (r.fd >= 0)
            close(r.fd);
    }
}

static int open_backend(struct session *s, const struct codec_msg *request, const void *data)
{
    if (request->width < 0 || request->height < 0 || request->width > 8192 ||
        request->height > 8192 || request->channels < 0 || request->channels > 8 ||
        request->rate < 0 || request->rate > 384000 || request->size > 128 * 1024 ||
        request->fps < 0 || request->fps > 240 || request->bitrate < 0 ||
        request->stride < 0 || request->slice < 0 || request->stride > 8192 || request->slice > 8192 ||
        !memchr(request->mime, '\0', sizeof request->mime))
        return -EINVAL;

    int result = s->software_only ? -ENOTSUP :
        hardware_open(&s->backend, request, data, emit, s);
    s->hardware = result == 0;
    if (result < 0)
        result = software_open(&s->backend, request, data, emit, s);
    if (!result)
        fprintf(stderr, "marble_codec=%s|backend=%s|mime=%s|direction=%s\n", "opened",
                s->hardware ? "hw=v4l2-msm-vidc" : "sw=libavcodec", request->mime,
                request->flags & CODEC_ENCODE ? "encode" : "decode");
    else
        fprintf(stderr, "marble_codec=open_failed|error=%d|mime=%s\n", result, request->mime);
    return result;
}

static int process(struct session *s, const struct codec_msg *request, const void *data,
                   struct codec_msg *reply, int *fd)
{
    struct backend *b = &s->backend;
    if (!b->instance) {
        if (request->op == CODEC_QUERY && !request->size &&
            memchr(request->mime, '\0', sizeof request->mime))
            return (!s->software_only && hardware_available(request)) ||
                software_available(request) ? 0 : -ENOTSUP;
        if (request->op == CODEC_OPEN)
            return open_backend(s, request, data);
        return -EPROTO;
    }

    switch (request->op) {
    case CODEC_PUSH:
        if (request->size)
            return b->push(b->instance, request, data);
        break;
    case CODEC_PULL: {
        if (request->size)
            break;
        int result = s->count ? 0 : b->pull(b->instance);
        if (result < 0)
            return result;
        if (!s->count)
            return -EAGAIN;
        struct result item = pop(s);
        *reply = item.msg;
        *fd = item.fd;
        return 0;
    }
    case CODEC_FLUSH:
        if (request->size)
            break;
        discard(s);
        return b->flush(b->instance);
    case CODEC_DRAIN:
        if (!request->size)
            return b->drain(b->instance);
        break;
    case CODEC_BITRATE:
        if (!request->size && request->bitrate > 0)
            return b->bitrate ? b->bitrate(b->instance, request->bitrate) : -ENOTSUP;
        break;
    default:
        break;
    }
    return -EPROTO;
}

int main(void)
{
    struct ucred credentials;
    socklen_t size = sizeof credentials;
    if (getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &credentials, &size) < 0 ||
        size != sizeof credentials || (credentials.uid != 100000 && credentials.uid != 0))
        return EXIT_FAILURE;

    const char *software_only = getenv("MARBLE_DROIDMEDIA_SOFTWARE_ONLY");
    struct session session = {
        .software_only = software_only && !strcmp(software_only, "1"),
    };
    for (;;) {
        struct codec_msg request;
        int input;
        int result = codec_recv(STDIN_FILENO, &request, &input);
        if (result)
            break;
        struct codec_msg reply = {0};
        int output = -1;
        void *data = NULL;
        if (input >= 0)
            data = mmap(NULL, request.size, PROT_READ, MAP_PRIVATE, input, 0);
        reply.status = data == MAP_FAILED ? -errno : process(&session, &request, data, &reply, &output);
        if (input >= 0) {
            if (data != MAP_FAILED)
                munmap(data, request.size);
            close(input);
        }
        reply.magic = CODEC_MAGIC;
        reply.op = request.op;
        result = codec_send(STDIN_FILENO, &reply, output);
        if (output >= 0)
            close(output);
        if (result || reply.status == -EPROTO || request.op == CODEC_QUERY)
            break;
    }
    if (session.backend.instance)
        session.backend.destroy(session.backend.instance);
    discard(&session);
    return EXIT_SUCCESS;
}
