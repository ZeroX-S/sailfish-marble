/* SPDX-License-Identifier: LGPL-2.1-only
 * DSME 0.84.9 telemetry for mainline Marble. No thermal limits are imposed
 * here. Existing kernel cooling policy and other sensors remain in control.
 * The battery can appear after the system bus, once PMIC GLINK is up.
 */
#include <dsme/modules.h>
#include <dsme/timers.h>
#include "thermalmanager.h"
#include "dbusproxy.h"
#include "marble-temps.h"

struct source {
    const char *label;
    bool (*read)(int *);
    thermal_object_t *object;
    dsme_timer_t notify;
    int temperature;
    bool valid;
};
static struct source sources[] = {
    { .label = "battery", .read = battery },
    { .label = "core", .read = cpu_max }
};
static dsme_timer_t discover_id;
static unsigned retries;
static struct source *data(const thermal_object_t *obj)
{
    return thermal_object_get_sensor_data(obj);
}
static void cleanup(thermal_object_t *obj)
{
    struct source *s = data(obj);
    if (s->notify) dsme_destroy_timer(s->notify);
    s->notify = 0;
    s->valid = false;
    s->object = NULL;
}
static const char *name(const thermal_object_t *obj) { return data(obj)->label; }
static const char *depends(const thermal_object_t *obj) { (void)obj; return NULL; }
static bool status(const thermal_object_t *obj, THERMAL_STATUS *state, int *value)
{
    struct source *s = data(obj);
    if (!s->valid) return false;
    *state = THERMAL_STATUS_NORMAL; /* monitoring only, valid samples only */
    *value = s->temperature;
    return true;
}
static bool delay(const thermal_object_t *obj, int *min_s, int *max_s)
{
    *min_s = data(obj)->valid ? THERMAL_STATUS_POLL_DELAY_DEFAULT_MINIMUM : 5;
    *max_s = data(obj)->valid ? THERMAL_STATUS_POLL_DELAY_DEFAULT_MAXIMUM : 10;
    return true;
}
static int ready(void *ctx)
{
    struct source *s=ctx;
    s->notify=0;
    thermal_object_handle_update(s->object);
    return 0;
}
static bool sample(thermal_object_t *obj)
{
    struct source *s=data(obj);
    s->valid=s->read(&s->temperature);
    if (!s->notify) s->notify=dsme_create_timer(0, ready, s);
    return s->notify!=0;
}
static const thermal_sensor_vtab_t vtable = {
    .tsv_delete_cb=cleanup, .tsv_get_name_cb=name,
    .tsv_get_depends_on_cb=depends, .tsv_get_status_cb=status,
    .tsv_get_poll_delay_cb=delay, .tsv_read_sensor_cb=sample
};
static int discover(void *unused)
{
    (void)unused;
    discover_id=0;
    bool missing=false;
    for (size_t i=0; i<sizeof sources/sizeof sources[0]; ++i) {
        struct source *s=&sources[i];
        if (s->object) continue;
        THERMAL_STATUS previous;
        int value;
        if (thermal_manager_get_sensor_status(s->label,&previous,&value)) continue;
        if (!s->read(&value)) { missing=true; continue; }
        s->object=thermal_object_create(&vtable,s);
        if (s->object) thermal_manager_register_object(s->object);
        else missing=true;
    }
    /* Bounded retries for remoteproc startup. Do not hold boot or request
     * a wakeup merely to discover a missing device. */
    if (missing && retries++ < 30)
        discover_id=dsme_create_timer(2000,discover,NULL);
    return 0;
}
static void clear_all(void)
{
    if (discover_id) dsme_destroy_timer(discover_id);
    discover_id=0;
    retries=0;
    for (size_t i=0; i<sizeof sources/sizeof sources[0]; ++i)
        if (sources[i].object) thermal_object_delete(sources[i].object);
}
DSME_HANDLER(DSM_MSGTYPE_DBUS_CONNECTED, from, msg)
{
    (void)from; (void)msg;
    if (!discover_id) discover_id=dsme_create_timer(1,discover,NULL);
}
DSME_HANDLER(DSM_MSGTYPE_DBUS_DISCONNECT, from, msg)
{
    (void)from; (void)msg;
    clear_all();
}
module_fn_info_t message_handlers[] = {
    DSME_HANDLER_BINDING(DSM_MSGTYPE_DBUS_CONNECTED),
    DSME_HANDLER_BINDING(DSM_MSGTYPE_DBUS_DISCONNECT),
    {0}
};
void module_init(module_t *m) { (void)m; }
void module_fini(void) { clear_all(); }
