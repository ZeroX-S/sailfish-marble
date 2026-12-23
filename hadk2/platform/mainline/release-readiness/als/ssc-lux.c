/* SPDX-License-Identifier: AGPL-3.0-or-later
 * One independent, bounded ambient_light reader over the existing SSC service.
 * Does not open the HAL queue, create input, control display, or start services.
 */
#include "libssc-sensor-light.h"
#include <math.h>
#include <stdio.h>
static unsigned total, changed, nonzero;
static float low, high, latest;
static gint64 started;
static gboolean end(gpointer loop) {
    g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}
static void sample(SSCSensorLight *s, float lux, void *data) {
    (void)s;(void)data;
    if (!isfinite(lux) || lux < 0 || lux > 1000000) return;
    if (!total) {
        low=high=lux;
        printf("first_ms=%lld|first_lux=%.3f\n",
               (long long)((g_get_monotonic_time()-started)/1000),lux);
    } else {
        if ((unsigned)lux!=(unsigned)latest) changed++;
        if (lux<low) low=lux;
        if (lux>high) high=lux;
    }
    nonzero += lux>0;
    total++;
    latest=lux;
}
int main(void) {
    setvbuf(stdout,NULL,_IOLBF,0);
    GError *e=NULL;
    GMainLoop *loop=g_main_loop_new(NULL,FALSE);
    started=g_get_monotonic_time();
    SSCSensorLight *s=ssc_sensor_light_new_sync(NULL,&e);
    if (!s) { fprintf(stderr,"ssc_init_error=%s\n", e?e->message:"unknown");return 10; }
    char *name=NULL;
    g_object_get(s,SSC_SENSOR_NAME,&name,NULL);
    printf("ssc_available=1|name=%s\n",name?name:"none");
    g_free(name);
    gulong listener=g_signal_connect(s,"measurement",G_CALLBACK(sample),NULL);
    if (!ssc_sensor_light_open_sync(s,NULL,&e)) {
        fprintf(stderr,"ssc_open_error=%s\n",e?e->message:"unknown");return 11;
    }
    g_timeout_add(3800,end,loop);
    g_main_loop_run(loop);
    g_signal_handler_disconnect(s,listener);
    gboolean closed=ssc_sensor_light_close_sync(s,NULL,&e);
    printf("ssc_samples=%u|changes_whole_lux=%u|positive=%u|closed=%d\n",total,changed,nonzero,closed);
    if(total) printf("range_lux=%.3f,%.3f\n", low,high);
    g_main_loop_unref(loop);
    g_object_unref(s);
    return !closed?12:total?0:13;
}
