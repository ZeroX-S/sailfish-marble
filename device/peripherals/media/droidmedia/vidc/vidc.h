// SPDX-License-Identifier: MIT
#ifndef MARBLE_VIDC_H
#define MARBLE_VIDC_H

#include <stdbool.h>
#include <stdint.h>
#include <time.h>
#include <linux/videodev2.h>

enum vidc_port { VIDC_OUTPUT, VIDC_CAPTURE };
enum vidc_phase {
    VIDC_IDLE,
    VIDC_WAIT_SOURCE,
    VIDC_RUNNING,
    VIDC_WAIT_LAST,
    VIDC_RECONFIGURE,
    VIDC_DRAINED,
    VIDC_FAILED,
};

struct vidc_queue {
    struct v4l2_pix_format_mplane format;
    uintmax_t queued;
    unsigned int count;
    bool allocated;
    bool streaming;
};

struct vidc_buffer {
    unsigned int index;
    unsigned int bytes_used;
    unsigned int data_offset;
    uint32_t flags;
    struct timeval timestamp;
};

struct vidc_session {
    // Returns zero or a negative errno. The caller serializes all calls.
    int (*driver_ioctl)(void *driver, unsigned long request, void *arg);
    void *driver;
    struct vidc_queue queues[2];
    struct v4l2_rect visible;
    enum vidc_phase phase;
    bool encoder;
    bool draining;
};

int vidc_fd_ioctl(void *driver, unsigned long request, void *arg);
// Caller owns the open nonblocking device fd and all DMA-BUF fds until dequeued
// or until the associated queue is destroyed. Close the device after VIDC_FAILED.
int vidc_configure(struct vidc_session *session, bool encoder, uint32_t codec,
                   unsigned int width, unsigned int height);
int vidc_allocate(struct vidc_session *session, enum vidc_port port, unsigned int count);
int vidc_enqueue(struct vidc_session *session, enum vidc_port port, unsigned int index,
                 int dmabuf, unsigned int bytes, struct timeval timestamp);
int vidc_stream_on(struct vidc_session *session, enum vidc_port port);
// Consume POLLPRI events before CAPTURE buffers or restart operations.
int vidc_event(struct vidc_session *session);
int vidc_dequeue(struct vidc_session *session, enum vidc_port port, struct vidc_buffer *buffer);
// After initial SOURCE_CHANGE or a reconfiguration LAST, obtains the new linear format.
// Allocate, queue and start CAPTURE again after this call.
int vidc_prepare_capture(struct vidc_session *session);
int vidc_drain(struct vidc_session *session);
int vidc_resume(struct vidc_session *session);
// A seek calls this, configures the same session again, and submits fresh codec
// headers and a key unit. It discards both queues instead of reporting EOS.
int vidc_flush(struct vidc_session *session);

#endif
