#!/bin/bash
set -eu
cd "$1"
# Only getSensorsList on the normal Sailfish libgbinder API. Never re-initialize the HAL.
sed '/if (sensors\[i\].type > 0/i\        g_print("sensor_info|type=%d|handle=%d|flags=%u|min_delay=%d|max_delay=%d\\n",sensors[i].type,sensors[i].handle,sensors[i].flags,sensors[i].min_delay,sensors[i].max_delay);' probe-hidl-sensors.c > list.c
cc -O2 -Werror -Wall -Wextra -Ilibgbinder/include -Ilibglibutil/include list.c ./libgbinder.so.1 -Wl,--allow-shlib-undefined $(pkg-config --libs --cflags glib-2.0) -o hidl-list
readelf -d hidl-list|grep NEEDED
