/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <string.h>
#include <pulse/proplist.h>
#include <pulsecore/core.h>
#include <pulsecore/module.h>
#include <pulsecore/sink-input.h>

PA_MODULE_AUTHOR("Marble Sailfish port");
PA_MODULE_DESCRIPTION("Share the Sailfish media volume with explicitly tagged media");
PA_MODULE_VERSION("17.0");
PA_MODULE_LOAD_ONCE(true);

static pa_hook_result_t media_role(pa_core *core, pa_sink_input_new_data *data, void *userdata)
{
    const char *role = pa_proplist_gets(data->proplist, PA_PROP_MEDIA_ROLE);
    (void)core;
    (void)userdata;
    /* An untagged client goes through the original V9 application map.
     * Leave calls, alarms, UI events and explicit restore groups untouched. */
    if (!role || pa_proplist_contains(data->proplist, "module-stream-restore.id"))
        return PA_HOOK_OK;
    if (strcmp(role, "music") && strcmp(role, "video") &&
        strcmp(role, "game") && strcmp(role, "media"))
        return PA_HOOK_OK;
    pa_proplist_sets(data->proplist, PA_PROP_MEDIA_ROLE, "x-maemo");
    return PA_HOOK_OK;
}

int pa__init(pa_module *module)
{
    pa_module_hook_connect(module, &module->core->hooks[PA_CORE_HOOK_SINK_INPUT_NEW],
                           PA_HOOK_EARLY - 10, (pa_hook_cb_t)media_role, NULL);
    return 0;
}

void pa__done(pa_module *module)
{
    (void)module;
}
