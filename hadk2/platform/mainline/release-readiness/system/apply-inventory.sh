#!/bin/sh
# Additive RPM transaction. No binding, restarting or opening video nodes.
set -eu
umask 077
case ${ACTION:-check} in check|install|undo) ;; *) exit 2;; esac
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|action=${ACTION:-check}"
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
h=adaptation-marble-ssu-devices-0.1-2.noarch
v=adaptation-marble-iris-firmware-path-0.1-1.noarch
cfg=/usr/share/csd/settings.d/92-marble-verified-hw-settings.ini
link=/lib/firmware/qcom/vpu/vpu20_4v.mbn
orig=/var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn
digest=62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365
w=$(mktemp -d /run/marble-inventory.XXXXXXXX)
cd "$w"
changed=0
undo(){
  set --
  for p in "$h" "$v";do if rpm -q "$p" >/dev/null;then set -- "$@" "$p"; fi; done
  if [ "$#" -gt 0 ];then
    rpm -e --test "$@" && "$bb" timeout -k 3 30 rpm -ev "$@" || return 1
  fi
  [ ! -e "$cfg" ] && [ ! -L "$cfg" ] && [ ! -L "$link" ] && [ ! -e "$link" ]
}
finish(){
 rc=$?
 trap - EXIT INT HUP TERM
 if [ "$changed" = 1 ];then
   echo compensating_install=begin
   if undo && ssu-sysinfo -f|sort|cmp - before;then echo restored=1; else echo restored=0;rc=90;fi
 fi
 cd /
 rm -rf -- "$w"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' INT HUP TERM
tar -xf "$PROBE"
printf '%s  %s\n' \
 c61b8990a7d50e07d80ec5e9a9fc60e450775d09853fac9c1822491da45bef09 "$h.rpm" \
 6fe855aaa3603c35ed0ebbc89f9c1bbaa371218e18000f8b8b76845ce25bfbeb "$v.rpm" |sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' "$h.rpm")" = "$h" ]
[ "$(rpm -qp --qf '%{NEVRA}' "$v.rpm")" = "$v" ]
checkenv(){
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
 [ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
 [ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
 [ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
 [ "$(cat /sys/class/video4linux/video0/name)" = qcom-iris-decoder ]
 [ "$(cat /sys/class/video4linux/video1/name)" = qcom-iris-encoder ]
 for f in /sys/fs/ext4/*/errors_count;do [ "$(cat "$f")" = 0 ];done
 for u in mce dsme sensorfwd marble-halium-hwc2-session marble-halium-audio-prepare marble-halium-camera sshd.socket;do systemctl is-active --quiet "$u";done
 rpm -V --noscripts adaptation-marble-native-aw88263s adaptation-marble-hardware-capabilities adaptation-marble-halium-official-std ssu-sysinfo
}
ids(){
 for n in lipstick pulseaudio mce dsme-server sensorfwd;do echo "$n=$(pidof "$n")";done
 systemctl show marble-halium-camera.service -p MainPID
}
verify(){
 rpm -V --noscripts "$h" "$v"
 [ "$(rpm -qf "$cfg")" = "$h" ]
 [ "$(rpm -qf "$link")" = "$v" ]
 [ "$(readlink "$link")" = "$orig" ]
 echo "$digest  $link" |sha256sum -c -
 echo "ffb73d9911714f634763d0fec5803e0c5d992bc51a0912432db76c2f9c9d82bf  $cfg" |sha256sum -c -
}
checkenv
ids > oldpids
cat oldpids
[ -n "$(pidof lipstick)" ] && [ -n "$(pidof pulseaudio)" ] || exit 10
if [ "${ACTION:-check}" = undo ]; then
 verify
 undo
 checkenv
 echo rollback=done
 exit 0
fi
[ "$(readlink -f "$orig")" = "$orig" ]
[ "$(stat -c '%u:%a' "$orig")" = 0:644 ]
[ "$(findmnt -n -o TARGET --target "$orig")" = / ]
[ "$(stat -Lc '%d:%i' /vendor/firmware/vpu20_4v.mbn)" = "$(stat -Lc '%d:%i' "$orig")" ]
echo "$digest  $orig" |sha256sum -c -
for p in adaptation-marble-ssu-devices adaptation-marble-iris-firmware-path;do if rpm -q "$p" >/dev/null; then exit 3;fi;done
for f in $(rpm -qpl "$h.rpm" "$v.rpm");do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 4;done
ssu-sysinfo -k |sort > keys
ssu-sysinfo -f |sort > before
[ "$(wc -l < before)" = 6 ]
for i in BackCamera FrontCamera BackCameraFlashlight DisplayBacklight Bluetooth CellularData Display NFC SIMCardSlot TouchScreen Vibrator WLAN AccelerationSensor GyroSensor CompassSensor ProximitySensor; do
 echo "Feature_$i"
done | cat before - | sort -u > expect
[ "$(wc -l < expect)" = 22 ]
rpm -K --nosignature "$h.rpm" "$v.rpm"
rpm -Uvh --test "$h.rpm" "$v.rpm"
# Install and remove the same RPM payloads in a short-lived private RPM root.
# Dependencies and scriptlets are checked on the real root in the test above.
mkdir "$w/trial"
rpm --root "$w/trial" --initdb
rpm --root "$w/trial" -i --nodeps --noscripts --notriggers "$h.rpm" "$v.rpm"
[ "$(readlink "$w/trial$link")" = "$orig" ]
echo "ffb73d9911714f634763d0fec5803e0c5d992bc51a0912432db76c2f9c9d82bf  $w/trial$cfg"|sha256sum -c -
rpm --root "$w/trial" -e --noscripts --notriggers "$h" "$v"
[ ! -e "$w/trial$cfg" ] && [ ! -L "$w/trial$link" ] || exit 7
echo private_payload_roundtrip=pass
ids |cmp - oldpids
if [ "${ACTION:-check}" = check ];then echo preflight=pass;exit 0;fi
changed=1
"$bb" timeout -k 3 35 rpm -Uvh "$h.rpm" "$v.rpm"
verify
ssu-sysinfo -k |sort |cmp - keys
ssu-sysinfo -f |sort > after
cmp after expect
cat after
rpm -e --test "$h" "$v"
checkenv
ids |cmp - oldpids
changed=0
echo "installed=2|features=22|keymap=same|rpm_erase_test=pass|pids=same|firmware_path=pass"
