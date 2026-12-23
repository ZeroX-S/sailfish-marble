#!/bin/sh
set -eu
for p in /run/mbl-hold.* /run/marble-alscc.* /run/marble-wave11e-probe.* /etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf;do
 [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 44
done
if grep -Eq '/run/(mbl-hold|marble-wave11e-probe|marble-alscc)[.]' /proc/self/mountinfo;then exit 45;fi
echo "confirm_cleanup=scratch-absent|mounts-absent|system-dropin-absent"
#!/bin/sh
# Existing service state, unit-file hashes and its own prior message only.
# Do not call the A/B tool or perform any block-device access.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
case "$(uname -r)" in 7.2.8) ;; *)exit 1;;esac
id=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$id|lxc=$(lxc-info -n android -pH)|uptime=$(cut -d' ' -f1 /proc/uptime)"
unit=marble-ab-mark-successful.service
sha256sum "/etc/systemd/system/$unit" /usr/libexec/marble-official/ab/marble-ab-mark-successful
rpm -qf "/etc/systemd/system/$unit" /usr/libexec/marble-official/ab/marble-ab-mark-successful
for name in graphical.target marble-halium-hwc2-session.service droid-hal-init.service "$unit" start-user-session.service display.service;do
 raw=$("$bb" timeout -k 1 3 systemctl show "$name" -p ActiveEnterTimestampMonotonic -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p ActiveState -p SubState -p Result -p NRestarts -p ExecMainStatus -p MainPID)
 echo "unit=$name|$(echo "$raw"|tr '\n' '|')"
done
"$bb" timeout -k 1 3 systemctl show "$unit" -p FragmentPath -p DropInPaths -p UnitFileState -p ConditionResult -p After -p Requisite -p NeedDaemonReload -p TimeoutStartUSec
"$bb" timeout -k 1 6 taskset -c 0 nice -n 19 journalctl --no-pager -b -u "$unit" -n 20 -o short-monotonic |awk '
 /^\[[ ]*[0-9]+[.][0-9]+\]/ && /marble_ab=/{split($0,a,"]");sub(/^\[[ ]*/,"",a[1]); sub(/^.*marble_ab=/,"");if($0~/^[0-9a-z_=|-]+$/)print "entry="a[1]"|marble_ab="$0}'
echo "clicks=$(getconf CLK_TCK)"
for name in lipstick pulseaudio;do
 p=$(pidof "$name")
 echo "process=$name|pid=$p|start=$(awk '{print $22}' "/proc/$p/stat")"
done
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
#!/bin/sh
# Identity only. Do not open PCM, change audio, issue inputs or activate an app.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
printf 'boot=';cat /proc/sys/kernel/random/boot_id
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
rpm -V adaptation-marble-native-aw88263s adaptation-marble-volume-keys adaptation-marble-halium-audio adaptation-marble-halium-voicecall
cd /usr/share/marble-native-aw88263s
sha256sum -c SHA256SUMS
[ "$(sha256sum snd-soc-aw88261.ko|cut -d' ' -f1)" = c3822dfb3d9293cf3cfdd97e0ae9849650d6cb4e228fcdba7cce1b3ffba64b1e ]
[ "$(od -An -tx1 -v /sys/module/snd_soc_aw88261/notes/.note.gnu.build-id | tr -d ' \n')" = 040000001400000003000000474e5500471b065a141cfc2b914b26a4dcff08379b768635 ]
[ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
[ "$(cat /sys/module/snd_q6apm/parameters/marble_tdm_endpoint)" = 2 ]
[ "$(cat /sys/module/q6prm_clocks/parameters/marble_v9_tdm)" = Y ]
[ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
systemctl is-active --quiet marble-halium-audio-prepare.service
printf 'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=%s|lipstick=%s\n' "$(pidof pulseaudio)" "$(pidof lipstick)"
