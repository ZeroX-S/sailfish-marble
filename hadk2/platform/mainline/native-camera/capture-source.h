#ifndef MARBLE_CAMERA_CAPTURE_SOURCE_H
#define MARBLE_CAMERA_CAPTURE_SOURCE_H

#include "raw10-nv12.h"

struct marble_camera_source;

struct marble_camera_source *marble_camera_open(const char *device);
int marble_camera_fd(const struct marble_camera_source *source);
int marble_camera_next(struct marble_camera_source *source, struct marble_raw10_image *frame);
bool marble_camera_release(struct marble_camera_source *source);
void marble_camera_close(struct marble_camera_source *source);

#endif
