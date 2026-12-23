// SPDX-License-Identifier: LGPL-2.1-only
// Private observer. Never load in a system MCE instance. All three display
// data pipes are local to this process, with no display driver loaded.
#include <stdint.h>
#include <glib.h>
#include <gmodule.h>
#include <stdio.h>
#include <unistd.h>
#include "mce.h"
static guint observer;
static int phase;
static gboolean step(gpointer unused) {
    (void)unused;
    ++phase;
    if (phase == 4) {
        datapipe_exec_full(&display_state_curr_pipe, GINT_TO_POINTER(MCE_DISPLAY_ON));
        datapipe_exec_full(&display_state_next_pipe, GINT_TO_POINTER(MCE_DISPLAY_ON));
    } else if (phase == 32) {
        datapipe_exec_full(&display_state_next_pipe, GINT_TO_POINTER(MCE_DISPLAY_OFF));
        datapipe_exec_full(&display_state_curr_pipe, GINT_TO_POINTER(MCE_DISPLAY_OFF));
    }
    gconstpointer val=datapipe_exec_full(&display_brightness_pipe,GINT_TO_POINTER(50));
    fprintf(stderr,"als_observe=%d|target=%d|active=%d|available=%d|raw=%d|filtered=%d|setting=50|out=%d\n",
            phase,datapipe_get_gint(display_state_next_pipe),
            datapipe_get_gint(light_sensor_active_pipe),datapipe_get_gint(light_sensor_available_pipe),
            datapipe_get_gint(light_sensor_actual_pipe),datapipe_get_gint(light_sensor_filtered_pipe),GPOINTER_TO_INT(val));
    if (phase>=36) { observer=0;return G_SOURCE_REMOVE; }
    return G_SOURCE_CONTINUE;
}
G_MODULE_EXPORT const gchar *g_module_check_init(GModule *module) {
    (void)module;
    if (getpid()==1 || access("/run/marble-only-light-test",R_OK) || !access("/sys/class",F_OK) ||
        !access("/sys/power",F_OK) || !access("/dev/fb0",F_OK) || !access("/dev/snd",F_OK))
        return "must run in private no-hardware test view";
    observer=g_timeout_add(250,step,NULL);
    return NULL;
}
G_MODULE_EXPORT void g_module_unload(GModule *module) {
    (void)module;
    if (observer)g_source_remove(observer);
}
