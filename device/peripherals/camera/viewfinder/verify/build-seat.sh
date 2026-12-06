#!/bin/sh
# Add the camera application's stock camera-key shutter gesture to the test seat.
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
w=/tmp/marble-preview-weston/weston-10.0.1
awk '
/    int action, x, y;/ {
 print "    if (strcmp(buffer, \"camera-down\") == 0 || strcmp(buffer, \"camera-up\") == 0) {"
 print "        struct timespec timestamp;"
 print "        clock_gettime(CLOCK_MONOTONIC, &timestamp);"
 print "        notify_key(&preview->seat, &timestamp, KEY_CAMERA,"
 print "            strcmp(buffer, \"camera-down\") == 0 ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED,"
 print "            STATE_UPDATE_AUTOMATIC);"
 print "        return 0;"
 print "    }"
}
{print}' /tmp/marble-preview-weston/virtual-seat.c > virtual-seat.c
cc -std=gnu11 -Wall -Wextra -Werror -O2 -fPIC -shared -I"$w/include" -I"$w/libweston" \
    -I/usr/include/pixman-1 virtual-seat.c -o root/marble-native-weston/lib/weston/preview-seat.so
