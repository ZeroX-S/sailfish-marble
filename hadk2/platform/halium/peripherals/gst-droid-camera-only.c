// SPDX-License-Identifier: GPL-2.0-only
#include <dlfcn.h>
#include <gst/gst.h>
#include <stdbool.h>

#define PACKAGE "marble-camera"

static gboolean register_camera_plugin(GstPlugin *plugin)
{
    static const struct {
        const char *name;
        const char *get_type;
        const char *debug_category;
    } elements[] = {
        { "droidcamsrc", "gst_droidcamsrc_get_type", "gst_droid_camsrc_debug" },
        { "droideglsink", "gst_droideglsink_get_type", "gst_droid_eglsink_debug" },
        { "droidvideotexturesink", "gst_droidvideotexturesink_get_type",
          "gst_droid_videotexturesink_debug" },
    };
    const char *path = g_getenv("MARBLE_GST_DROID_CAMERA_LIBRARY");
    if (!path || path[0] != '/')
        return FALSE;
    void *implementation = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!implementation) {
        g_warning("Cannot load Sailfish DroidMedia elements: %s", dlerror());
        return FALSE;
    }
    bool (*initialize)(void) = dlsym(implementation, "droid_media_init");
    if (!initialize)
        return FALSE;

    /* Keep the release's element implementations loaded for the lifetime of
     * their GTypes. The camera and sinks use the original DroidMedia library.
     */
    for (size_t i = 0; i < G_N_ELEMENTS(elements); ++i) {
        GType (*get_type)(void) = dlsym(implementation, elements[i].get_type);
        GstDebugCategory **debug = dlsym(implementation, elements[i].debug_category);
        if (!get_type || !debug)
            return FALSE;
        GST_DEBUG_CATEGORY_INIT(*debug, elements[i].name, 0, elements[i].name);
        if (!gst_element_register(plugin, elements[i].name, GST_RANK_PRIMARY, get_type()))
            return FALSE;
    }

    return initialize() ? TRUE : FALSE;
}

GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, marbledroidcamera,
                  "Marble DroidMedia camera", register_camera_plugin,
                  "0.1", "GPL", PACKAGE, "https://sailfishos.org/")
