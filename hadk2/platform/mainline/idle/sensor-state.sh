#!/bin/sh
# Readiness & recovery contract for the system SensorFW service.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
cat /usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
systemctl show sensorfwd -p RestrictNamespaces -p TimeoutStopUSec -p TimeoutStartUSec -p KillMode -p Restart -p ActiveState -p ReloadPropagatedFrom -p PropagatesStopTo -p UpheldBy -p BindReadOnlyPaths -p DropInPaths -p ExecMainPID -p StartLimitBurst -p StartLimitIntervalUSec
for srv in mce dsme sensorfwd marble-halium-sensor-hal marble-ims-ipv6-policy droid-hal-init;do
 echo "unit=$srv";systemctl show "$srv" -p NeedDaemonReload -p NRestarts -p MainPID -p ActiveState
done
ls -ld /{etc,run,usr/lib}/systemd/system/sensorfwd.service.d 2>/dev/null ||:
command -v systemd-run
systemctl list-jobs --no-legend
busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager local.SensorManager availablePlugins ||:
busctl --system --auto-start=no --timeout=2 call org.ofono /ril_0 org.ofono.VoiceCallManager GetCalls 2>/dev/null |awk '{print "voice_count=" $2}' ||:
busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state ||:
