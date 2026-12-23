#!/bin/sh
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for m in get_tklock_mode get_display_status get_call_state get_inactivity_status;do
 printf '%s=' "$m"
 busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$m" ||:
done
for p in /run/marble-als-session.* /run/mbl-channels.* /run/marble-alscc.*;do [ ! -e "$p" ] ||exit 48;done
for m in /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/backlight/ae94000.dsi.0/brightness /sys/class/kgsl/kgsl-3d0/device/power/runtime_status /sys/class/kgsl/kgsl-3d0/gpufaults;do echo "$m=$(cat "$m")";done
for x in /sys/class/drm/card*-DSI-*/;do [ ! -d "$x" ] || { echo "connected=$(cat "${x}status")|enabled=$(cat "${x}enabled")"; };done
for f in /sys/kernel/debug/dri/?/state;do if [ -f "$f" ]; then echo "atomic=$f";grep -E '^(crtc|connector|[[:space:]]*(enable|active|mode):?=)' "$f" |head -16;fi;done
for ev in kgsl_issueibcmds adreno_cmdbatch_submitted kgsl_gen7_irq_status;do f=/sys/kernel/debug/tracing/events/kgsl/$ev/format; [ ! -f "$f" ]||grep 'print fmt' "$f"|cut -c1-200;done
p=$(pidof sensorfwd)
journalctl -b _PID="$p" -n 65 -o cat --no-pager |grep -Ei 'wake|error|fail|warning|invalid'|head -18
echo "now=$p|mce=$(pidof mce)|lipstick=$(pidof lipstick)|qt_camera_open=$(pidof jolla-camera >/dev/null && echo 1 ||echo 0)"
