#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|kernel=$(uname -r)"
for path in /run/mbl-estage.* /sys/fs/cgroup/lxc.*.marble-view-* /run/lxc/marble-view-* /run/marble-halium/hardware-policy /usr/share/marble-init-policy;do
 if [ -e "$path" ] || [ -L "$path" ];then echo "retained=$path";fi
done
awk '$5 ~ /mbl-estage|hardware-policy|marble-view-/ {n++} END {print "outside_mounts="n+0}' /proc/self/mountinfo
stat -c 'stage=%n|mode=%u:%g:%a' /run/marble-halium /run/marble-halium/root
sha256sum /run/marble-halium/android.conf /usr/libexec/marble-official/start-android
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
echo "android=$(lxc-info -n android -pH)|state=$(lxc-info -n android -sH)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
for p in /usr/libexec/marble-policy-launch /usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf /run/mbl-estage.* /sys/fs/cgroup/lxc.*.marble-view-* /run/lxc/marble-view-*;do
 [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 40
done
echo 'launcher_absent=1|private_cgroups=0'
#!/bin/sh
set -eu
for p in /run/marble-obs-disk.* /run/marble-temp-rpm.* /run/marble-power-cycle.*;do [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 62;done
echo "observer_paths=0"
rpm -q --qf 'observer=%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-dsme-temperature
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |sort|sha256sum|awk '{print "all="$1}'
if grep -Eq 'marble-thermal[.]so|marble-iphb[.]so' /proc/328/maps;then exit 73;fi
echo 'running_observer=absent'
for n in battery_temperature core_temperature estimate_surface_temperature;do
 busctl --system --timeout=2 --auto-start=no call com.nokia.thermalmanager /com/nokia/thermalmanager com.nokia.thermalmanager "$n" |sed "s/^/$n=/"
done
if grep -Eq '/run/(marble-temp-rpm|marble-power-cycle)[.]' /proc/self/mountinfo;then exit 63;fi
echo "observer_mounts=0"
rpm -V --noscripts dsme adaptation-marble-dsme-temperature
sha256sum /usr/lib64/dsme/marble-thermal.so /etc/dsme/modules.conf
[ ! -e /usr/lib64/dsme/marble-iphb.so ]
#!/bin/sh
# No RPM operation other than queries, no service activation.
set -eu
bb=/usr/libexec/marble-official/busybox
[ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
for name in /run/mbl-estage.* /run/marble-light-package.* /run/marble-alscc.* /run/marble-wave11e-probe.* /usr/share/marble-init-policy /run/marble-halium/hardware-policy;do
    [ ! -e "$name" ] && [ ! -L "$name" ] ||exit 51
done
if grep -Eq '/run/(mbl-estage|marble-light-package|marble-alscc|marble-wave11e-probe)[.]' /proc/self/mountinfo;then exit 52;fi
if rpm -q adaptation-marble-init-policy;then exit 53;fi
echo "delivery=clean|policy=absent|mounts=absent|tmpfs_gone=1"
echo "packages=$("$bb" timeout -k 2 14 taskset -c 0 nice -n 19 rpm -qa|wc -l)"
for f in /usr/libexec/marble-official/start-android /usr/libexec/marble-startup/prepare-graphics.sh /etc/marble-halium/codec2-software/android.conf /etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf;do
 sha256sum "$f"
 rpm -qf "$f"
done
systemctl show droid-hal-init -p MainPID -p NRestarts -p ActiveState
date -u +%FT%TZ
#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
for x in /run/mbl-health.* /run/mbl-bind2.* /run/marble-halium/hardware-policy /run/marble-halium/init-policy;do
 [ ! -e "$x" ] && [ ! -L "$x" ] || exit 44
done
echo "temporary_paths=0"
if grep -E '/run/(mbl-health|mbl-bind2)[.]' /proc/self/mountinfo;then exit 45;fi
echo 'temporary_mounts=0'
for p in hwservicemanager mce dsme-server sensorfwd usb_moded lipstick pulseaudio;do
 n=$(pidof "$p")
 echo "process=$p|pid=$n|start=$(awk '{print $22}' /proc/"$n"/stat)"
done
for x in binder hwbinder vndbinder;do
 stat -Lc "live=$x|node=%t:%T|mount=%d|ino=%i" "/dev/$x"
done
if pidof android.hardware.health@2.1-service >/dev/null;then exit 46;fi
echo 'health_worker=absent'
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temperature=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
echo "failed=$(systemctl --failed --no-legend|wc -l)"
sha256sum /run/marble-halium/android.conf /usr/share/marble-halium/android.conf
/usr/libexec/marble-official/busybox timeout -k 1 6 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
for key in vendor.boot-hal-1-2 vendor.ipacm health-hal-2-1 vendor.ims_rtp_daemon vendor.qcrild vendor.qcrild2;do
 echo "observed=$key|$(getprop init.svc.$key)"
done
EOS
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
rpm -V --noscripts adaptation-marble-native-aw88263s adaptation-marble-volume-keys adaptation-marble-halium-audio adaptation-marble-halium-voicecall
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
