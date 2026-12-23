#!/bin/sh
set -eu

dropin=/run/systemd/user/lipstick.service.d/90-marble-hwc2.conf
generator=/usr/libexec/marble-halium-hwc2/generate-lipstick-dropin.sh
# Compare the running init's root to our root before touching its runtime files.
if [ ! -f "$dropin" ] || [ ! -x "$generator" ] ||
   [ ! -S /run/systemd/private ] || [ ! / -ef /proc/1/root ] ||
   [ "$(cat /proc/1/comm)" != systemd ]; then
    exit 0
fi

touch_dev=$(readlink -f /dev/input/marble-touch) || touch_dev=
if [ ! -c "$touch_dev" ]; then
    # A sidecar uses the touch path from its generated unit and may lack the alias.
    touch_dev=$(sed -n 's/^Environment=QT_QPA_EVDEV_TOUCHSCREEN_PARAMETERS=\(\/dev\/input\/event[0-9][0-9]*\)$/\1/p; s/^ExecStart=.* -plugin evdevtouch:\(\/dev\/input\/event[0-9][0-9]*\)\( .*\)\{0,1\}$/\1/p' "$dropin")
fi
if [ ! -c "$touch_dev" ]; then
    touch_dev=/dev/input/event2
fi
[ -c "$touch_dev" ] || exit 0
exec "$generator" "$touch_dev" "$dropin"
