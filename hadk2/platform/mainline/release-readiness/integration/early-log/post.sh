#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "early_boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
for path in /run/marble-alscc.* /run/marble-wave11e-probe.* /run/mbl-window.* /run/marble-early-log /run/systemd/system/marble-early-log.service /run/systemd/system/sysinit.target.wants/marble-early-log.service;do
 [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 12
done
if grep -E '/run/(mbl-window|marble-alscc|marble-wave11e-probe)[.]' /proc/self/mountinfo;then exit 13;fi
echo "clean=1|early_units=0|private_mounts=0"
for comm in systemd-journald lipstick pulseaudio mce dsme-server sensorfwd;do
 pid=$(pidof "$comm")
 echo "process=$comm|pid=$pid|start=$(awk '{print $22}' /proc/"$pid"/stat)"
done
echo "journald_restarts=$(systemctl show systemd-journald.service -p NRestarts --value)"
echo "basis=$(systemctl show marble-boot-history.service -p FragmentPath --value)"
echo "fd_kind=$(stat -c %t:%T /dev/kmsg)"
echo "journal_sequence=$(od -An -tu8 /run/systemd/journal/kernel-seqnum|tr -d ' \n')"
set -- /var/lib/marble-boot-history/????????-"$(cat /proc/sys/kernel/random/boot_id)".state
[ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ]
stat -c 'boot_summary=%u:%g:%a' "$1"
grep -E '^(started_ms|finished_ms|visible_samples|lit_samples|kgsl_ahb)=[0-9]+$' "$1"
sha256sum /etc/systemd/journald.conf
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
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
