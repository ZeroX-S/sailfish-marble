#include <gst/gst.h>

#define PACKAGE "marble-camera"

GType gst_openh264enc_get_type(void);

static gboolean plugin_init(GstPlugin *plugin)
{
    return gst_element_register(plugin, "marbleopenh264enc", GST_RANK_NONE,
        gst_openh264enc_get_type());
}

GST_PLUGIN_DEFINE(GST_VERSION_MAJOR, GST_VERSION_MINOR, marbleh264,
    "Marble camera H.264 software encoder", plugin_init, "3.0", "BSD",
    PACKAGE, "https://sailfishos.org/")
