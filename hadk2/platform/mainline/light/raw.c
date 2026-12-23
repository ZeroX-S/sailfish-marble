// SPDX-License-Identifier: AGPL-3.0-or-later
// Only paired samples from this unprivileged ambient-light subscription.
// See libssc/data/ssc-sensor-light.proto. No HAL initialization or setter.
#include <unistd.h>
#include <math.h>
#include <string.h>
#include <stdio.h>
#include <stdint.h>
#include "libssc-sensor-light.h"
static guint64 high, low;
static int signals, events, malformed;
static float last;
static int parse(const unsigned char *p, size_t n, float *a, int *quality) {
    unsigned count=0;
    *quality=-1;
    while (n) {
        unsigned key=*p++; --n;
        if(key==16 && n && *p<=3 && *quality==-1) {
            *quality=*p++; --n;
            continue;
        }
        unsigned bytes=4;
        if(key==10 && n && *p<128) {bytes=*p++; --n;}
        else if(key!=13)return -1;
        if (!bytes || bytes%4 || bytes>n || count+bytes/4>16)return -1;
        memcpy(a+count,p,bytes);
        p+=bytes;n-=bytes;count+=bytes/4;
    }
    for (unsigned i=0;i<count;i++)if(!isfinite(a[i]))return -1;
    return *quality>=0 && count ? (int)count:-1;
}
static void report(GObject *client,guint32 kind,guint64 sh,guint64 sl,GArray *arr,gpointer data) {
    (void)client;(void)data;
    if(kind!=1025 || sh!=high || sl!=low || !arr)return;
    int accuracy;
    float a[16]={};
    int count=parse((const unsigned char*)arr->data,arr->len,a,&accuracy);
    if (count<1){++malformed;printf("invalid_shape=%u\n",arr->len);return;}
    ++events;
    last=a[0];
    if (events<=12){
        printf("event=%d|data_count=%d|quality=%d|lux=%.6g",events,count,accuracy,(double)last);
        if(count>1)printf("|raw=%.6g",(double)a[1]);
        puts("");
    }
}
static void sample(SSCSensorLight *sensor,float lux,gpointer data) {
    (void)sensor;(void)data;
    if(++signals<=12)printf("measured=%d|lux=%.6g\n",signals,(double)lux);
    if(!isfinite(lux)||lux<0||lux!=last)++malformed;
}
static gboolean quit(gpointer loop) {g_main_loop_quit(loop);return G_SOURCE_REMOVE;}
int main(void){
    if(getuid()!=100000 || geteuid()!=100000)return 2;
    setvbuf(stdout,NULL,_IOLBF,0);
    GError *error=NULL;
    GMainLoop *loop=g_main_loop_new(NULL,FALSE);
    SSCSensorLight *light=ssc_sensor_light_new_sync(NULL,&error);
    if(!light)return 3;
    char *name=NULL,*type=NULL;
    GObject *client=NULL;
    g_object_get(light,SSC_SENSOR_CLIENT,&client,SSC_SENSOR_UID_HIGH,&high,SSC_SENSOR_UID_LOW,&low,
                 SSC_SENSOR_NAME,&name,SSC_SENSOR_DATA_TYPE,&type,NULL);
    if(!client||g_strcmp0(name,"tcs3701")||g_strcmp0(type,"ambient_light")||(!low&&!high))return 4;
    g_free(name);g_free(type);
    gulong rid=g_signal_connect(client,"report",G_CALLBACK(report),NULL);
    gulong mid=g_signal_connect(light,"measurement",G_CALLBACK(sample),NULL);
    if(!ssc_sensor_light_open_sync(light,NULL,&error))return 5;
    printf("source=tcs3701|type=ambient_light|uid=100000\n");
    g_timeout_add(3300,quit,loop);
    g_main_loop_run(loop);
    gboolean closed=ssc_sensor_light_close_sync(light,NULL,&error);
    g_signal_handler_disconnect(client,rid);
    g_signal_handler_disconnect(light,mid);
    g_object_unref(client);g_object_unref(light);g_main_loop_unref(loop);
    printf("events=%d|public=%d|malformed=%d|closed=%d\n",events,signals,malformed,closed);
    return closed && signals>0 && signals==events && !malformed ? 0:7;
}
