// SPDX-License-Identifier: LGPL-2.1-or-later
#ifndef GST_DROID_MARBLE_NATIVE_H
#define GST_DROID_MARBLE_NATIVE_H

#include <gst/gst.h>
#include <gst/video/video.h>
#include "backend.h"

struct droid_session {
    int fd;
    GstElement *element;
    gboolean submitted;
    gboolean drained;
};

typedef GstFlowReturn (*DroidOutput)(gpointer self, const struct codec_msg *, GstBuffer *);

#define DROID_VIDEO_RAW "video/x-raw,format=(string){I420,NV12},width=(int)[1,8192],height=(int)[1,8192]"
#define DROID_VIDEO_INPUT \
    "video/x-h264,alignment=(string)au,stream-format=(string){avc,avc3,byte-stream};" \
    "video/x-h265,alignment=(string)au,stream-format=(string){hvc1,hev1,byte-stream};video/x-vp9"
#define DROID_VIDEO_OUTPUT \
    "video/x-h264,alignment=(string)au,stream-format=(string)byte-stream;" \
    "video/x-h265,alignment=(string)au,stream-format=(string)byte-stream;video/x-vp9"
#define DROID_AAC "audio/mpeg,mpegversion=(int)4,stream-format=(string)raw"
#define DROID_AUDIO_RAW "audio/x-raw,format=(string)S16LE,layout=(string)interleaved,rate=(int)[8000,384000],channels=(int)[1,8]"

GType gst_droid_vdec_get_type(void);
GType gst_droid_venc_get_type(void);
GType gst_droid_adec_get_type(void);
GType gst_droid_aenc_get_type(void);

const char *droid_caps_mime(const GstStructure *);
GstBuffer *droid_caps_config(const GstStructure *);
void droid_close(struct droid_session *);
gboolean droid_open(struct droid_session *, struct codec_msg *, const char *, GstBuffer *);
gboolean droid_flush(struct droid_session *);
GstFlowReturn droid_process(struct droid_session *, GstBuffer *, gint64, unsigned int,
                            DroidOutput, gpointer);
GstFlowReturn droid_drain(struct droid_session *, DroidOutput, gpointer);
GstFlowReturn droid_receive(struct droid_session *, DroidOutput, gpointer, gboolean eos);
GstBuffer *droid_pack_video(GstBuffer *, const GstVideoInfo *);
gboolean droid_copy_video(GstBuffer *, GstBuffer *, const GstVideoInfo *);

#endif
