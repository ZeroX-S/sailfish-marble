/* SPDX-License-Identifier: BSD-2-Clause */
#include <gst/gst.h>

#define PACKAGE "marble-camera"

GType gst_openh264enc_get_type(void);

static gboolean plugin_init(GstPlugin *plugin)
{
    return gst_element_register(plugin, "marbleh264enc", GST_RANK_NONE,
                                gst_openh264enc_get_type());
}

GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, marbleh264compat,
                  "Marble camera OpenH264 encoder compatibility name",
                  plugin_init, "3.0", "BSD", PACKAGE, "https://sailfishos.org/")
