// SPDX-License-Identifier: AGPL-3.0-or-later
// One sensor connection per private Unix socket. No Android HAL initialization.
#define _GNU_SOURCE
#include "libssc-sensor-light.h"
#include <glib-unix.h>
#include <unistd.h>
#include <signal.h>
#include <sys/socket.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static GMainLoop *loop;
static unsigned samples;
static gint64 last;
static gboolean trace;
static gboolean stopped;
static gboolean finish(gpointer unused)
{
    (void)unused;
    stopped = TRUE;
    if (loop) g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}

static gboolean disconnected(gint fd, GIOCondition flags, gpointer unused)
{
    (void)fd; (void)flags;
    return finish(unused);
}

static void measurement(SSCSensorLight *sensor, float lux, void *user)
{
    (void)sensor; (void)user;
    if (stopped || !isfinite(lux) || lux < 0 || lux > 1000000) return;
    // libssc reports intensity only. Time the received event with CLOCK_MONOTONIC,
    // which SensorFW uses for TimedUnsigned. Never timestamp an empty startup.
    gint64 now = g_get_monotonic_time();
    if (now <= last) return;
    char line[64];
    int n = snprintf(line, sizeof line, "%" G_GINT64_FORMAT " %u\n", now, (unsigned)lux);
    if (n <= 0 || n >= (int)sizeof line ||
        send(STDOUT_FILENO,line,(size_t)n,MSG_NOSIGNAL|MSG_DONTWAIT) != n) {
        finish(NULL);
        return;
    }
    ++samples;
    last = now;
    if (trace) fprintf(stderr,"als_event=%u|monotonic_us=%" G_GINT64_FORMAT "|lux=%u\n",samples,now,(unsigned)lux);
}

int main(void)
{
    struct ucred peer = {0};
    socklen_t size = sizeof peer;
    if (!geteuid() || getsockopt(STDIN_FILENO,SOL_SOCKET,SO_PEERCRED,&peer,&size)
        || size != sizeof peer || peer.uid != 0) return 2;
    trace = !g_strcmp0(g_getenv("MARBLE_ALS_TRACE"),"1");
    GError *error = NULL;
    loop = g_main_loop_new(NULL,FALSE);
    g_unix_fd_add(STDIN_FILENO,G_IO_HUP|G_IO_IN|G_IO_NVAL|G_IO_ERR,disconnected,NULL);
    g_unix_signal_add(SIGTERM,finish,NULL);
    alarm(12);
    SSCSensorLight *light = ssc_sensor_light_new_sync(NULL,&error);
    if (!light) {
        fprintf(stderr,"als_open=failed|stage=discover\n");
        g_clear_error(&error);
        return 3;
    }
    char *name=NULL;
    g_object_get(light,SSC_SENSOR_NAME,&name,NULL);
    gboolean recognized = !g_strcmp0(name,"tcs3701");
    g_free(name);
    if (!recognized || stopped) {
        g_object_unref(light);
        return stopped ? 0 : 4;
    }
    gulong listener=g_signal_connect(light,"measurement",G_CALLBACK(measurement),NULL);
    gboolean opened=ssc_sensor_light_open_sync(light,NULL,&error);
    if (opened) {
        alarm(0);
        if (trace) fprintf(stderr,"als_open=tcs3701|pid=%d|uid=%d\n",(int)getpid(),(int)geteuid());
        if (!stopped) g_main_loop_run(loop);
    }
    alarm(5);
    g_signal_handler_disconnect(light,listener);
    gboolean closed=opened && ssc_sensor_light_close_sync(light,NULL,&error);
    if (trace || !closed)
        fprintf(stderr,"als_closed=%d|samples=%u|pid=%d\n",closed,samples,(int)getpid());
    g_clear_error(&error);
    g_object_unref(light);
    g_main_loop_unref(loop);
    return closed ? 0 : 5;
}
