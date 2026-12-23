#!/usr/bin/env python3
"""Add a bounded, verified memfd gate to the exact standard-19 HWC script."""
import argparse
import hashlib
from pathlib import Path

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('baseline',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
data=a.baseline.read_bytes()
assert hashlib.sha256(data).hexdigest()=='69ae7a94ce517946045fcb356dd5195b1fd4da211d14dda26303ed02fd92b5ad'
source=data.decode()
old='''if [ "$(android /system/bin/getprop sys.use_memfd)" != true ]; then
    prepare=/run/marble-hwc2-prepare
    [ -f "$prepare/config-bound" ] && [ "$(cat "$prepare/boot-id")" = "$boot" ] ||
        fail android-memfd
    android /system/bin/setprop sys.use_memfd true &&
        [ "$(android /system/bin/getprop sys.use_memfd)" = true ] || fail android-memfd
fi
'''
new='''# The Android start barrier must publish the live, boot-owned config bind.
/usr/libexec/marble-startup/prepare-graphics.sh verify || fail android-graphics-preparation
android_memfd() { "$bb" timeout -k 1 2 lxc-attach -n android --clear-env -- "$@" </dev/null; }
read -r memfd_uptime _ < /proc/uptime
memfd_deadline=$(( ${memfd_uptime%%.*} + 15 ))
memfd_attempts=0
while :; do
    memfd_attempts=$((memfd_attempts + 1))
    memfd_pid=$("$bb" timeout -k 1 2 lxc-info -n android -pH) || fail android-memfd-session-query
    [ "$memfd_pid" = "$android_pid" ] || fail android-memfd-session-changed
    memfd_value=$(android_memfd /system/bin/getprop sys.use_memfd) || memfd_value=unavailable
    if [ "$memfd_value" != true ]; then
        android_memfd /system/bin/setprop sys.use_memfd true || :
        memfd_value=$(android_memfd /system/bin/getprop sys.use_memfd) || memfd_value=unavailable
    fi
    [ "$memfd_value" != true ] || break
    read -r memfd_uptime _ < /proc/uptime
    [ "${memfd_uptime%%.*}" -lt "$memfd_deadline" ] || fail android-memfd-readiness-timeout
    sleep 0.25
done
printf 'marble_hwc2_memfd=ready|boot_id=%s|attempts=%s|prepared=verified\\n' "$boot" "$memfd_attempts"
'''
assert source.count(old)==1
a.output.write_text(source.replace(old,new))
