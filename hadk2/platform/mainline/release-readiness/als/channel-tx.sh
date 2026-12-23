#!/bin/sh
# Compatible service-local overlay. No daemon-reload and no service restart.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
case ${ACTION:-check} in check|install|remove);;*) exit 2;;esac
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|action=${ACTION:-check}"
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
rpmname=adaptation-marble-sensorfw-als
id=$rpmname-0.15.3-1.aarch64
file=$id.rpm
base=/usr/lib64/sensord-qt5/libalssensor-qt5.so
candidate=/usr/lib64/marble-als/libalssensor-qt5.so
cfg=/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
bb=/usr/libexec/marble-official/busybox
original=2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c
new=7bb3f8784aab49fcd04beaa392dee253ab97d1c0d5cfa2074e6cef13bcb0b89f
w=$(mktemp -d /run/marble-als-rpm.XXXXXXXX)
cd "$w"
changed=0
undo(){
 if rpm -q "$id" >/dev/null;then
  rpm -e --test "$id" && "$bb" timeout -k 3 32 rpm -ev "$id" || return 1
 fi
 [ ! -e "$cfg" ] && [ ! -e "$candidate" ] && echo "$original  $base"|sha256sum -c -
}
finish(){
 rc=$?;trap - EXIT INT TERM HUP
 if [ "$changed" = 1 ];then
  if undo;then echo restored=pass;else rc=90;fi
 fi
 cd /
 rm -rf -- "$w"
 exit "$rc"
}
trap finish EXIT
trap 'exit 1' INT TERM HUP
safe(){
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
 [ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
 [ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
 [ "$(systemctl --failed --no-legend --no-pager|wc -l)" = 0 ]
 for f in /sys/fs/ext4/*/errors_count;do [ "$(cat "$f")" = 0 ];done
 for svc in sensorfwd marble-halium-sensor-hal marble-halium-sensor-registry marble-halium-camera mce dsme marble-halium-audio-prepare sshd.socket;do systemctl is-active --quiet "$svc";done
 rpm -V --noscripts sensorfw-qt5 hybris-libsensorfw-qt5-binder qt5-qtsensors-plugin-sensorfw adaptation-marble-native-aw88263s
 echo "$original  $base"|sha256sum -c -
}
ids(){
 for s in sensorfwd marble-halium-sensor-hal marble-halium-sensor-registry marble-halium-camera mce dsme;do
  systemctl show "$s.service" -p MainPID -p NRestarts
 done
 pidof lipstick;pidof pulseaudio
}
payload(){
 echo "$new  $1$candidate"|sha256sum -c -
 echo "dca82df074c688de4608924c4ce40ec0a6411296f1feab0f0f156f8f13fe40fe  $1$cfg"|sha256sum -c -
}
if [ "${ACTION:-check}" = remove ];then
 rpm -V --noscripts "$id"
 payload ""
 undo
 echo restored_on_disk=pass
 exit 0
fi
safe
ids > started
cat started
cp "$PROBE" "$file"
echo "16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59  $file"|sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' "$file")" = "$id" ]
rpm -K --nosignature "$file"
if rpm -q "$rpmname" >/dev/null;then exit 4;fi
for f in $(rpm -qpl "$file") /etc/systemd/system/sensorfwd.service.d/95-marble-als.conf;do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 7;done
rpm -Uvh --test "$file"
mkdir trial
rpm --root "$w/trial" --initdb
rpm --root "$w/trial" -i --nodeps --noscripts --notriggers "$file"
payload trial
[ "$(sed -n 's/^BindReadOnlyPaths=//p' "trial$cfg")" = "-$candidate:$base" ]
# Verify the service-manager syntax and read-only path without starting any sensor daemon.
"$bb" timeout -k 2 15 systemd-run --quiet --wait --collect --property=ProtectSystem=full --property="BindReadOnlyPaths=-$w/trial$candidate:$base" /bin/sh -ec '
 echo "$1  $2"|sha256sum -c -
 ldd -r "$2" > "$3" 2>&1
 ! grep -E "undefined symbol|not found" "$3"
' check "$new" "$base" "$w/linkage"
[ -s linkage ]
if grep -E 'undefined symbol|not found' linkage;then exit 8;fi
echo "transient_binding=pass|relocations=pass"
rpm --root "$w/trial" -e --noscripts --notriggers "$id"
[ ! -e "trial$cfg" ] && [ ! -e "trial$candidate" ] || exit 9
ids|cmp - started
echo "$original  /proc/$(pidof sensorfwd)/root$base"|sha256sum -c -
echo preflight=pass
[ "${ACTION:-check}" = install ] || exit 0
changed=1
"$bb" timeout -k 4 36 rpm -Uvh "$file"
payload ""
rpm -V --noscripts "$id"
rpm -e --test "$id"
safe
ids|cmp - started
echo "$original  /proc/$(pidof sensorfwd)/root$base"|sha256sum -c -
changed=0
echo 'als_installed=1|original_unchanged=1|activation=pending|erase_test=pass|pids=unchanged'
