// SPDX-License-Identifier: GPL-2.0-only
#include <radio_client.h>
#include <radio_instance.h>

struct observation {
    GMainLoop *loop;
    gboolean died;
};

static void client_died(RadioClient *client, gpointer data)
{
    struct observation *observation = data;
    (void)client;
    observation->died = TRUE;
    g_main_loop_quit(observation->loop);
}

static gboolean expired(gpointer data)
{
    struct observation *observation = data;
    g_main_loop_quit(observation->loop);
    return G_SOURCE_REMOVE;
}

int main(int argc, char **argv)
{
    if (argc > 2)
        return 2;
    const char *version = argc == 2 ? argv[1] : "1.2";
    RADIO_INTERFACE interface;
    if (g_str_equal(version, "1.2")) {
        interface = RADIO_INTERFACE_1_2;
    } else if (g_str_equal(version, "1.5")) {
        interface = RADIO_INTERFACE_1_5;
    } else {
        return 2;
    }
    RadioInstance *instance = radio_instance_new_with_modem_slot_version_and_interface(
        "/dev/hwbinder", "slot1", "/ril_0", 0, interface, RADIO_AIDL_INTERFACE_NONE);
    if (!instance) {
        g_printerr("marble_radio_client=blocked|stage=callback-registration\n");
        return 1;
    }
    if (instance->version != interface) {
        g_printerr("marble_radio_client=blocked|stage=interface-version|actual=%d\n",
                   instance->version);
        radio_instance_unref(instance);
        return 1;
    }
    RadioClient *client = radio_client_new(instance);
    if (!client) {
        radio_instance_unref(instance);
        return 1;
    }
    struct observation observation = { .loop = g_main_loop_new(NULL, FALSE), .died = FALSE };
    gulong death_handler = radio_client_add_death_handler(client, client_died, &observation);
    guint timer = g_timeout_add_seconds(22, expired, &observation);
    g_print("marble_radio_client=observing|slot=1|transport=hidl-%s|interface=%d\n",
            version, instance->version);
    g_main_loop_run(observation.loop);
    if (observation.died)
        g_source_remove(timer);
    radio_client_remove_handler(client, death_handler);
    const gboolean alive = !observation.died && !instance->dead;
    g_print("marble_radio_client=%s|slot=1|callback_attempted=1|ril_connected=%d\n",
            alive ? "ready" : "blocked", radio_client_connected(client));
    g_main_loop_unref(observation.loop);
    radio_client_unref(client);
    radio_instance_unref(instance);
    return alive ? 0 : 1;
}
