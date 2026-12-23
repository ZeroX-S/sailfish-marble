// SPDX-License-Identifier: GPL-2.0-only
#ifndef MARBLE_WIFI_HIDL_CLIENT_H
#define MARBLE_WIFI_HIDL_CLIENT_H
#include <glib.h>

typedef struct marble_wifi_hal MarbleWifiHal;
MarbleWifiHal *marble_wifi_hal_new(void);
gboolean marble_wifi_hal_set_enabled(MarbleWifiHal *hal, gboolean enabled);
void marble_wifi_hal_free(MarbleWifiHal *hal);
#endif
