// SPDX-License-Identifier: MIT
#include "droidmediacamera.h"
#include "droidmediaconstants.h"
#include "droidmediarecorder.h"

#include <stddef.h>

// The Marble camera uses Camera3 through marblecamsrc. This ABI advertises
// zero droidmedia cameras and never opens a camera, recorder, or torch.
int droid_media_camera_get_number_of_cameras(void)
{
    return 0;
}

bool droid_media_camera_get_info(DroidMediaCameraInfo *info, int camera_number DM_UNUSED)
{
    if (info)
        *info = (DroidMediaCameraInfo){0};
    return false;
}

void droid_media_camera_constants_init(DroidMediaCameraConstants *constants)
{
    if (constants)
        *constants = (DroidMediaCameraConstants){0};
}

DroidMediaCamera *droid_media_camera_connect(int camera_number DM_UNUSED)
{
    return NULL;
}

bool droid_media_camera_set_torch_mode(bool enabled DM_UNUSED)
{
    return false;
}

#define CAMERA_UNAVAILABLE(operation) \
    bool droid_media_camera_##operation(DroidMediaCamera *camera DM_UNUSED) { return false; }

CAMERA_UNAVAILABLE(reconnect)
CAMERA_UNAVAILABLE(lock)
CAMERA_UNAVAILABLE(unlock)
CAMERA_UNAVAILABLE(start_preview)
CAMERA_UNAVAILABLE(is_preview_enabled)
CAMERA_UNAVAILABLE(start_recording)
CAMERA_UNAVAILABLE(is_recording_enabled)
CAMERA_UNAVAILABLE(start_auto_focus)
CAMERA_UNAVAILABLE(cancel_auto_focus)
#undef CAMERA_UNAVAILABLE

void droid_media_camera_disconnect(DroidMediaCamera *camera DM_UNUSED) {}
void droid_media_camera_stop_preview(DroidMediaCamera *camera DM_UNUSED) {}
void droid_media_camera_stop_recording(DroidMediaCamera *camera DM_UNUSED) {}

void droid_media_camera_set_callbacks(DroidMediaCamera *camera DM_UNUSED,
                                      DroidMediaCameraCallbacks *callbacks DM_UNUSED,
                                      void *data DM_UNUSED) {}

bool droid_media_camera_send_command(DroidMediaCamera *camera DM_UNUSED, int32_t cmd DM_UNUSED,
                                     int32_t arg1 DM_UNUSED, int32_t arg2 DM_UNUSED)
{
    return false;
}

bool droid_media_camera_store_meta_data_in_buffers(DroidMediaCamera *camera DM_UNUSED,
                                                  bool enabled DM_UNUSED)
{
    return false;
}

void droid_media_camera_set_preview_callback_flags(DroidMediaCamera *camera DM_UNUSED,
                                                  int flags DM_UNUSED) {}

bool droid_media_camera_set_parameters(DroidMediaCamera *camera DM_UNUSED,
                                       const char *params DM_UNUSED)
{
    return false;
}

char *droid_media_camera_get_parameters(DroidMediaCamera *camera DM_UNUSED)
{
    return NULL;
}

bool droid_media_camera_take_picture(DroidMediaCamera *camera DM_UNUSED, int msg_type DM_UNUSED)
{
    return false;
}

DroidMediaBufferQueue *droid_media_camera_get_buffer_queue(DroidMediaCamera *camera DM_UNUSED)
{
    return NULL;
}

DroidMediaBufferQueue *droid_media_camera_get_recording_buffer_queue(DroidMediaCamera *camera DM_UNUSED)
{
    return NULL;
}

void droid_media_camera_release_recording_frame(DroidMediaCamera *camera DM_UNUSED,
                                                DroidMediaCameraRecordingData *data DM_UNUSED) {}

nsecs_t droid_media_camera_recording_frame_get_timestamp(DroidMediaCameraRecordingData *data DM_UNUSED)
{
    return 0;
}

size_t droid_media_camera_recording_frame_get_size(DroidMediaCameraRecordingData *data DM_UNUSED)
{
    return 0;
}

void *droid_media_camera_recording_frame_get_data(DroidMediaCameraRecordingData *data DM_UNUSED)
{
    return NULL;
}

bool droid_media_camera_enable_face_detection(DroidMediaCamera *camera DM_UNUSED,
                                             DroidMediaCameraFaceDetectionType type DM_UNUSED,
                                             bool enabled DM_UNUSED)
{
    return false;
}

int32_t droid_media_camera_get_video_color_format(DroidMediaCamera *camera DM_UNUSED)
{
    return 0;
}

DroidMediaRecorder *droid_media_recorder_create(DroidMediaCamera *camera DM_UNUSED,
                                               DroidMediaCodecEncoderMetaData *meta DM_UNUSED)
{
    return NULL;
}

void droid_media_recorder_destroy(DroidMediaRecorder *recorder DM_UNUSED) {}

bool droid_media_recorder_start(DroidMediaRecorder *recorder DM_UNUSED)
{
    return false;
}

void droid_media_recorder_stop(DroidMediaRecorder *recorder DM_UNUSED) {}

void droid_media_recorder_set_data_callbacks(DroidMediaRecorder *recorder DM_UNUSED,
                                            DroidMediaCodecDataCallbacks *callbacks DM_UNUSED,
                                            void *data DM_UNUSED) {}
