/* SPDX-License-Identifier: LGPL-2.1-or-later
 * Synthetic Annex B H264 only. No audio, camera, UI or default plugin path. */
#include <gst/app/gstappsink.h>
#include <gst/app/gstappsrc.h>
#include <gst/video/video.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int width=320, height=240;
static guint count=8;
static const gchar *factories[] = {
    "h264parse","avdec_h264","v4l2h264dec","v4l2h264enc","v4l2slh264dec",
    "v4l2h265dec","v4l2vp9dec","v4l2h265enc","decodebin",NULL
};
static void inventory(void)
{
    for (unsigned i=0; factories[i]; ++i) {
        GstElementFactory *f=gst_element_factory_find(factories[i]);
        printf("factory=%s|rank=%d\n",factories[i], f ? (int)gst_plugin_feature_get_rank(GST_PLUGIN_FEATURE(f)) : -1);
        if(f) gst_object_unref(f);
    }
}
static unsigned average(const guint8 *p, gint step, unsigned x, unsigned y)
{
    unsigned sum=0;
    for(unsigned i=0;i<10;i++) for(unsigned j=0;j<10;j++) sum+=p[(y+i)*step+x+j];
    return sum/100;
}
static gboolean verify(GstSample *sample, unsigned n)
{
    if (n==0) {
        gchar *caps=gst_caps_to_string(gst_sample_get_caps(sample));
        printf("negotiated=%s\n",caps);
        g_free(caps);
    }
    GstVideoInfo info;
    GstVideoFrame frame;
    if(!gst_video_info_from_caps(&info,gst_sample_get_caps(sample)) ||
       info.width!=width || info.height!=height ||
       (GST_VIDEO_INFO_FORMAT(&info)!=GST_VIDEO_FORMAT_NV12 &&
        GST_VIDEO_INFO_FORMAT(&info)!=GST_VIDEO_FORMAT_I420) ||
       !gst_video_frame_map(&frame,&info,gst_sample_get_buffer(sample),GST_MAP_READ)) return FALSE;
    gint stride=GST_VIDEO_FRAME_PLANE_STRIDE(&frame,0);
    if(stride<width || stride>4096){gst_video_frame_unmap(&frame);return FALSE;}
    const guint8 *y=GST_VIDEO_FRAME_PLANE_DATA(&frame,0);
    guint a=average(y,stride,15,15),b=average(y,stride,55,15);
    guint c=average(y,stride,15,55),d=average(y,stride,55,55);
    if (width==1920) {
        guint last=average(y,stride,1890,1050);
        if ((n&1) ? last>75 : last<165) { gst_video_frame_unmap(&frame); return FALSE; }
    }
    gst_video_frame_unmap(&frame);
    printf("gst_frame=%u|format=%s|luma=%u,%u,%u,%u\n",n,gst_video_format_to_string(GST_VIDEO_INFO_FORMAT(&info)),a,b,c,d);
    return (n&1) ? (a>165 && b<75 && c<75 && d>165) :
                   (a<75 && b>165 && c>165 && d<75);
}
static void report_decoder(GstBin *bin, GstBin *sub, GstElement *element, gpointer user)
{
    (void)bin;(void)sub;(void)user;
    GstElementFactory *f=gst_element_get_factory(element);
    if(f && gst_element_factory_list_is_type(f,GST_ELEMENT_FACTORY_TYPE_DECODER))
        printf("chosen_decoder=%s\n",GST_OBJECT_NAME(f));
}
static gboolean push(GstElement *src,FILE *input)
{
    for (unsigned i=0;i<count;i++) {
        guint32 n=0;
        if (fread(&n,4,1,input)!=1 || !n || n>1048576) return FALSE;
        guint8 *p=g_malloc(n);
        if(fread(p,1,n,input)!=n){g_free(p);return FALSE;}
        GstBuffer *buf=gst_buffer_new_wrapped(p,n);
        GST_BUFFER_PTS(buf)=GST_BUFFER_DTS(buf)=gst_util_uint64_scale(i,GST_SECOND,24);
        GST_BUFFER_DURATION(buf)=GST_SECOND/24;
        if(gst_app_src_push_buffer(GST_APP_SRC(src),buf)!=GST_FLOW_OK)return FALSE;
    }
    return fgetc(input)==EOF && gst_app_src_end_of_stream(GST_APP_SRC(src))==GST_FLOW_OK;
}
#include "mp4.h"
int main(int argc,char **argv)
{
    if (argc!=2) return 2;
    setvbuf(stdout,NULL,_IOLBF,0);
    if (g_getenv("MARBLE_HD")) {width=1920;height=1080;count=48;}
    gst_init(NULL,NULL);
    inventory();
    if(!strcmp(argv[1],"scan")) return 0;
    if(!strcmp(argv[1],"mux") && count==48) return make_silent_mp4()?0:9;
    if(!strcmp(argv[1],"playbin") || !strcmp(argv[1],"playbin3"))
        return play_silent_mp4(argv[1],FALSE);
    if(!strcmp(argv[1],"multiseek") || !strcmp(argv[1],"multiseek3"))
        return play_silent_mp4(!strcmp(argv[1],"multiseek")?"playbin":"playbin3",TRUE);
    if(strcmp(argv[1],"avdec_h264") && strcmp(argv[1],"v4l2h264dec") &&
       strcmp(argv[1],"decodebin")) return 2;
    GError *e=NULL;
    gchar *cmd=g_strdup_printf("appsrc name=src format=time caps=video/x-h264,stream-format=byte-stream,alignment=au,width=%d,height=%d,framerate=24/1 ! h264parse ! %s ! video/x-raw,format=(string){NV12,I420} ! appsink name=sink sync=false wait-on-eos=false",width,height,argv[1]);
    GstElement *pipe=gst_parse_launch(cmd,&e);
    g_free(cmd);
    if(!pipe || e){fprintf(stderr,"gst_parse=%s\n",e?e->message:"no pipeline");g_clear_error(&e);if(pipe)gst_object_unref(pipe);return 3;}
    g_signal_connect(pipe,"deep-element-added",G_CALLBACK(report_decoder),NULL);
    GstElement *src=gst_bin_get_by_name(GST_BIN(pipe),"src");
    GstElement *sink=gst_bin_get_by_name(GST_BIN(pipe),"sink");
    GstBus *bus=gst_element_get_bus(pipe);
    gboolean ok=FALSE;
    unsigned frames=0;
    FILE *input=fopen("fixture.h264-framed","rb");
    if (!input || !src || !sink || gst_element_set_state(pipe,GST_STATE_PLAYING)==GST_STATE_CHANGE_FAILURE || !push(src,input)) goto done;
    for (;;) {
        GstSample *s=gst_app_sink_try_pull_sample(GST_APP_SINK(sink),3*GST_SECOND);
        if (!s) break;
        gboolean good=verify(s,frames);
        gst_sample_unref(s);
        if (!good || ++frames>count) goto done;
    }
    ok=(frames==count && gst_app_sink_is_eos(GST_APP_SINK(sink)));
done:
    if(input)fclose(input);
    GstMessage *msg=gst_bus_timed_pop_filtered(bus,500*GST_MSECOND,GST_MESSAGE_ERROR|GST_MESSAGE_EOS);
    if(msg && GST_MESSAGE_TYPE(msg)==GST_MESSAGE_ERROR){
        gchar *detail=NULL;
        gst_message_parse_error(msg,&e,&detail);
        fprintf(stderr,"gst_error=%s|%s\n",e?e->message:"unknown",detail?detail:"");
        g_clear_error(&e); g_free(detail);ok=FALSE;
    }
    ok=ok && msg && GST_MESSAGE_TYPE(msg)==GST_MESSAGE_EOS;
    if(msg)gst_message_unref(msg);
    gst_element_set_state(pipe,GST_STATE_NULL);
    if(src)gst_object_unref(src);
    if(sink)gst_object_unref(sink);
    gst_object_unref(bus);gst_object_unref(pipe);
    printf("gst_finished=%s|mode=%s|frames=%u\n",ok?"eos":"failed",argv[1],frames);
    return ok ? 0:4;
}
