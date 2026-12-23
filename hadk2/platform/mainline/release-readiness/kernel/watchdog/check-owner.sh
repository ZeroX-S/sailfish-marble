#!/bin/sh
# Never open a watchdog. Only report device-node existence, module alias text,
# filtered journal counts, and identity of the installed DSME binary.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
for path in /run/marble-alscc.* /run/mbl-wdt.*;do [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 33; done
echo "scratch=absent"
dsme=$(pidof dsme)
echo "dsme=$dsme|start=$(awk '{print $22}' /proc/"$dsme"/stat)"
sha256sum /usr/sbin/dsme /proc/"$dsme"/exe
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' dsme
rpm -V --noscripts dsme || echo "dsme_package_diff=present"
for k in /dev/watchdog /dev/watchdog0 /dev/watchdog1 /dev/twl4030_wdt;do
 [ ! -e "$k" ] && [ ! -L "$k" ] ||exit 34
done
for path in /lib/modules/7.2.8/modules.alias /usr/lib/modules/7.2.8/modules.alias;do
 [ -f "$path" ] ||continue
 echo "alias_path=$path"
 grep -E ' (qcom_wdt|pm8916_wdt|gunyah_wdt)$' "$path" ||:
 break
done
for f in /lib/modules/7.2.8/kernel/drivers/watchdog/qcom-wdt.ko* /lib/modules/7.2.8/kernel/drivers/watchdog/pm8916_wdt.ko*;do
 if [ -f "$f" ];then sha256sum "$f";fi
done
"$bb" timeout -k 1 8 taskset -c 0 nice -n 19 journalctl -b -u dsme.service -o short-monotonic --no-pager |awk '
 /^\[[ ]*[0-9]+[.][0-9]+\]/{
  if (!n++){split($0,x,"]"); sub(/^\[[ ]*/,"",x[1]);first=x[1]}
  if ($0~/Could not open any watchdog files/)no++
  if ($0~/no WD.s opened; WD kicking disabled/)disabled++
  if ($0~/Error setting WD period/)period++
  if ($0~/Error kicking WD/)kick++
  if (tolower($0)~/watchdog/)watchdog++
 }
 END{printf "retained=%d|first=%s|no_files=%d|disabled=%d|period_fail=%d|kick_fail=%d|watchdog_lines=%d\n",n+0,first,no+0,disabled+0,period+0,kick+0,watchdog+0}'
echo "suspended=$(cat /sys/power/suspend_stats/success)|failed=$(cat /sys/power/suspend_stats/fail)"
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|battery=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|dsme=$(pidof dsme)"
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
