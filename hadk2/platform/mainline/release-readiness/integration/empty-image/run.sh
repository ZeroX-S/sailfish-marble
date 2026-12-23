#!/bin/sh
set -eu
cache=/run/CACHE_ID
[ -d "$cache" ] && [ ! -L "$cache" ] && [ "$(readlink -f "$cache")" = "$cache" ]
[ "$(stat -c %u:%g:%a "$cache")" = 0:0:700 ]
[ "$(findmnt -nr -o TARGET --target "$cache")" = /run ]
echo "INPUT_HASH  $cache/inputs.sha256" |sha256sum -c - >/dev/null
work=$(mktemp -d /run/mbl-image9.XXXXXXXX)
case "$work" in /run/mbl-image9.????????) ;;*)exit 22;;esac
cleanup(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 [ ! -e "$work/isolated/root" ] && [ ! -e "$work/isolated/tool" ] ||exit 91
 rm -rf -- "$work"
 after=$(live_state) ||rc=92
 echo "$after"
 [ "$before" = "$after" ] && [ ! -e "$work" ] ||rc=93
 [ ! -e /marble-trial9 ] && [ ! -e /usr/share/marble-init-policy ] ||rc=94
 echo "clean=$rc|screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
 if [ "$rc" = 0 ];then echo "sailfish_test=ready|run=${work##*/}|scope=empty-ram-root|mode=TEST_MODE|host_modifications=0";fi
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 96' HUP INT TERM
echo "run=${work##*/}|mode=TEST_MODE"
cd "$work"
"$bb" timeout -k 3 22 taskset -c 0 nice -n 19 tar -xf -
echo 'MANIFEST_PIN  SHA256SUMS' |sha256sum -c -
"$bb" sha256sum -s -c SHA256SUMS
[ -z "$(find . ! -type d ! -type f -print -quit)" ]
mkdir -m700 "$work/isolated"
"$bb" timeout -k 5 560 taskset -c 0 nice -n 19 unshare --mount --net --uts --ipc --pid --fork --kill-child --propagation private sh ./isolate.sh "$cache" TEST_MODE
