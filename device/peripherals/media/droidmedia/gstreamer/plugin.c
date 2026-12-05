// SPDX-License-Identifier: LGPL-2.1-or-later
#include "native.h"

static gboolean register_codecs(GstPlugin *plugin)
{
    const guint rank = GST_RANK_PRIMARY + 1;
    return gst_element_register(plugin, "droidvdec", rank, gst_droid_vdec_get_type()) &&
           gst_element_register(plugin, "droidvenc", rank, gst_droid_venc_get_type()) &&
           gst_element_register(plugin, "droidadec", rank, gst_droid_adec_get_type()) &&
           gst_element_register(plugin, "droidaenc", rank, gst_droid_aenc_get_type());
}

#define PACKAGE "gstreamer1.0-droid"
GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, droid, "Native Marble codec broker",
                  register_codecs, "0.20260928.0", "LGPL", PACKAGE, "https://sailfishos.org/")
