/* SPDX-License-Identifier: LGPL-2.1-or-later
 * Run against the RPM-installed codec with only a locally generated silent MP4.
 * Exercise the standard playbin path, never a camera, audio sink, or display. */
static gboolean playback_eos(GstElement *pipe,GstClockTime timeout)
{
    GstBus *bus=gst_element_get_bus(pipe);
    GstMessage *msg=gst_bus_timed_pop_filtered(bus,timeout,GST_MESSAGE_EOS|GST_MESSAGE_ERROR);
    gboolean ok=msg && GST_MESSAGE_TYPE(msg)==GST_MESSAGE_EOS;
    if(msg && GST_MESSAGE_TYPE(msg)==GST_MESSAGE_ERROR) {
        GError *e=NULL;
        gchar *detail=NULL;
        gst_message_parse_error(msg,&e,&detail);
        fprintf(stderr,"mp4_error=%s|%s\n",e?e->message:"unknown",detail?detail:"");
        g_free(detail);g_clear_error(&e);
    }
    if(msg) gst_message_unref(msg);
    gst_object_unref(bus);
    return ok;
}
static gboolean make_silent_mp4(void)
{
    GError *e=NULL;
    static const char desc[]=
        "appsrc name=src format=time caps=video/x-h264,stream-format=byte-stream,"
        "alignment=au,width=1920,height=1080,framerate=24/1 ! h264parse ! "
        "video/x-h264,stream-format=avc,alignment=au ! mp4mux ! "
        "filesink location=cache/check.mp4";
    GstElement *pipe=gst_parse_launch(desc,&e);
    if(e || !pipe) {
        fprintf(stderr,"mux_parse_error=%s\n",e?e->message:"no pipeline");
        if(pipe) gst_object_unref(pipe);
        g_clear_error(&e);
        return FALSE;
    }
    GstElement *src=gst_bin_get_by_name(GST_BIN(pipe),"src");
    FILE *in=fopen("fixture.h264-framed","rb");
    gboolean ok=src && in &&
        gst_element_set_state(pipe,GST_STATE_PLAYING)!=GST_STATE_CHANGE_FAILURE &&
        push(src,in) && playback_eos(pipe,3*GST_SECOND);
    if(in) fclose(in);
    gst_element_set_state(pipe,GST_STATE_NULL);
    if(src) gst_object_unref(src);
    gst_object_unref(pipe);
    printf("mux_ok=%d\n",ok);
    return ok;
}
static gboolean wait_state(GstElement *p,GstState goal)
{
    GstState state=GST_STATE_VOID_PENDING;
    return gst_element_set_state(p,goal)!=GST_STATE_CHANGE_FAILURE &&
        gst_element_get_state(p,&state,NULL,2*GST_SECOND)==GST_STATE_CHANGE_SUCCESS &&
        state==goal;
}
static int play_silent_mp4(const gchar *mode,gboolean multi)
{
    if (count!=48 || !make_silent_mp4()) return 6;
    GstElement *pipe=gst_element_factory_make(mode,NULL);
    GstElement *sink=gst_element_factory_make("appsink","inspection");
    if(!pipe || !sink) return 7;
    gst_object_ref_sink(sink);
    GstCaps *caps=gst_caps_from_string("video/x-raw,format=(string){NV12,I420}");
    g_object_set(sink,"sync",TRUE,"caps",caps,"wait-on-eos",FALSE,"max-buffers",6u,NULL);
    gst_caps_unref(caps);
    gchar *path=g_canonicalize_filename("cache/check.mp4",NULL);
    gchar *uri=g_filename_to_uri(path,NULL,NULL);
    g_object_set(pipe,"video-sink",sink,"flags",1u,"uri",uri,NULL);
    g_free(uri);g_free(path);
    g_signal_connect(pipe,"deep-element-added",G_CALLBACK(report_decoder),NULL);
    guint frames=0,again=0;
    gboolean good=wait_state(pipe,GST_STATE_PLAYING);
    gint64 duration=0;
    if (good) good=gst_element_query_duration(pipe,GST_FORMAT_TIME,&duration) &&
                   llabs(duration-2*(gint64)GST_SECOND)<5000000;
    printf("duration_ns=%lld|started=%d\n",(long long)duration,good);
    const guint start[]={0,24,12,36,0};
    const guint samples[]={48,6,7,12,48};
    guint stages=multi ? G_N_ELEMENTS(start) : 2;
    for (guint pass=0;good && pass<stages;pass++) {
        guint initial=start[pass];
        guint wanted=multi ? samples[pass] : count-initial;
        if(pass) {
            good=gst_element_seek_simple(pipe,GST_FORMAT_TIME,
                  GST_SEEK_FLAG_FLUSH|GST_SEEK_FLAG_ACCURATE,gst_util_uint64_scale(initial,GST_SECOND,24)) &&
                  wait_state(pipe,GST_STATE_PLAYING);
            if(!good) break;
        }
        guint played=0;
        guint *n=&played;
        while (good && *n<wanted) {
            GstSample *s=gst_app_sink_try_pull_sample(GST_APP_SINK(sink),2*GST_SECOND);
            if(!s){good=FALSE;break;}
            guint i=initial+*n;
            GstClockTime t=GST_BUFFER_PTS(gst_sample_get_buffer(s));
            GstClockTime target=gst_util_uint64_scale(i,GST_SECOND,24);
            good=GST_CLOCK_TIME_IS_VALID(t) && llabs((gint64)t-(gint64)target)<3000000 &&
                 verify(s,i);
            if(!good) fprintf(stderr,"frame_or_pts_error=%u|pts=%llu\n",i,(long long unsigned)t);
            gst_sample_unref(s);
            if(!good)break;
            (*n)++;
            if (!pass && i==11) {
                gint64 pos=0,after=0;
                good=wait_state(pipe,GST_STATE_PAUSED) &&
                     gst_element_query_position(pipe,GST_FORMAT_TIME,&pos);
                g_usleep(170000);
                good=good && gst_element_query_position(pipe,GST_FORMAT_TIME,&after)
                    && llabs(pos-after)<5000000 && wait_state(pipe,GST_STATE_PLAYING);
                printf("pause_resume=%d|paused_delta_ns=%lld\n",good,(long long)(after-pos));
            }
        }
        if (pass) again+=played; else frames=played;
        gboolean at_end=(initial+wanted==count);
        if(at_end) good=playback_eos(pipe,good?2*GST_SECOND:GST_MSECOND) && good;
        printf("video_pass=%u|start=%u|frames=%u|result=%s\n",pass,initial,*n,
               good?(at_end?"eos":"seek"):"failed");
    }
    if(!good) playback_eos(pipe,50*GST_MSECOND);
    gst_element_set_state(pipe,GST_STATE_NULL);
    gst_object_unref(pipe);gst_object_unref(sink);
    printf("mp4_finished=%s|mode=%s|full=%u|seek=%u\n",good?"pass":"failed",mode,frames,again);
    return good?0:8;
}
