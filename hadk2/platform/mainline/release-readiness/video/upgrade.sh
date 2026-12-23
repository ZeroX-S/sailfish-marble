#!/bin/sh
# Upgrade the dedicated directory only. Profile contains one env directive.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
case ${ACTION:-check} in check|install|remove|unselect);;*)exit 2;;esac
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|action=${ACTION:-check}"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
old=adaptation-marble-gst-iris-1.28.6-1.aarch64
new=adaptation-marble-gst-iris-1.28.6-2.aarch64
app=adaptation-marble-gallery-iris-0.1-1.noarch
cfg=/etc/sailjail/permissions/jolla-gallery.profile
path=/usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
base=/usr/lib64/gstreamer-1.0/libgstvideo4linux2.so
sha1=102cb311a175656f93a17168f98eddc7e42e68857426a7ddce8e822fe6ae8de5
sha2=739ac03dd1e1c6b7cb113ac5c3891042301490bcdb21148442525980ae3e0ba0
w=$(mktemp -d /run/marble-iris-r2.XXXXXXXX)
cd "$w"
changed=0
undo(){
 if rpm -q "$app" >/dev/null;then
  rpm -e --test "$app" && "$bb" timeout -k 2 20 rpm -ev "$app"||return 1
 fi
 [ ! -e "$cfg" ] && [ ! -L "$cfg" ] || return 1
 if [ "${ACTION:-check}" = unselect ];then return 0;fi
 if rpm -q "$new" >/dev/null;then
  rpm -Uvh --oldpackage --test "$old.rpm" && "$bb" timeout -k 2 26 rpm -Uvh --oldpackage "$old.rpm" || return 1
 fi
 rpm -V --noscripts "$old" && echo "$sha1  $path"|sha256sum -c -
}
finish(){
 rc=$?; trap - EXIT TERM HUP INT
 if [ "$changed" = 1 ];then
  if undo; then echo restored=pass; else echo restored=failed;rc=90;fi
 fi
 cd /
 rm -rf -- "$w"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
tar -xf "$PROBE"
printf '%s  %s\n' \
 e2720a6dc1f9491db6e1ef23032d23299ba43c9e472303a6a50f4d07bd940b78 "$old.rpm" \
 b9262fe0b04ad706261b0af90501eac8f1a4525d48829612fe0c630ec1e1ffec "$new.rpm" \
 ce2f1ea47472617008586dc1902e488b87797df643935c4b1123fb14d8baa93a "$app.rpm"|sha256sum -c -
for p in "$old" "$new" "$app";do [ "$(rpm -qp --qf '%{NEVRA}' "$p.rpm")" = "$p" ];done
if [ "${ACTION:-check}" = remove ] || [ "${ACTION:-check}" = unselect ];then
 rpm -V --noscripts "$new"
 if rpm -q "$app" >/dev/null;then rpm -V --noscripts "$app";fi
 undo
 echo restored=pass
 exit
fi
safe(){
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
 [ "$(cat /sys/module/qcom_iris/refcnt)" = 0 ]
 [ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
 [ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
 for f in /sys/fs/ext4/*/errors_count;do [ "$(cat "$f")" = 0 ];done
 for svc in mce dsme sensorfwd marble-halium-camera marble-halium-hwc2-session marble-halium-audio-prepare sshd.socket;do systemctl is-active --quiet "$svc";done
 echo "35ed6346a4da397373952f8da5d15f1adc39c9051b2c4a99e4c4d6c7262edda3  $base"|sha256sum -c -
 rpm -V --noscripts sailjail firejail jolla-gallery gstreamer1.0-plugins-good adaptation-marble-native-aw88263s adaptation-marble-iris-firmware-path
}
ids(){
 for name in lipstick pulseaudio sensorfwd mce dsme-server;do pidof "$name"||return 1;done
 systemctl show marble-halium-camera.service -p MainPID
}
files(){
 echo "$sha2  $1$path"|sha256sum -c -
 echo "95dd397d4f3deba571eab406613c7052c6ecbad635fbd451af9643af8ee59dd0  $1$cfg"|sha256sum -c -
 [ "$(grep -v '^#' "$1$cfg")" = "env GST_PLUGIN_PATH_1_0=/usr/lib64/marble-iris/gstreamer-1.0" ]
}
safe
ids >before
sha256sum /usr/share/applications/jolla-gallery.desktop /usr/share/dbus-1/services/com.jolla.gallery.service /etc/sailjail/permissions/MarbleCameraAac.permission >preserve
if pidof jolla-gallery >/dev/null || rpm -q adaptation-marble-gallery-iris >/dev/null;then exit 6;fi
[ ! -e "$cfg" ] && [ ! -L "$cfg" ]||exit 7
[ "$(rpm -qf "$path")" = "$old" ]
rpm -V --noscripts "$old"
echo "$sha1  $path"|sha256sum -c -
rpm -K --nosignature *.rpm
rpm -Uvh --test "$new.rpm" "$app.rpm"
mkdir trial
trial(){
 rpm --root "$w/trial" "$@" --nodeps --noscripts --notriggers
}
rpm --root "$w/trial" --initdb
trial -i "$old.rpm"
trial -U "$new.rpm" "$app.rpm"
files trial
trial -e "$app"
trial -U --oldpackage "$old.rpm"
echo "$sha1  trial$path"|sha256sum -c -
[ ! -e "trial$cfg" ]
ids|cmp - before
echo private_upgrade_and_rollback=pass
if [ "${ACTION:-check}" = check ];then exit 0;fi
changed=1
"$bb" timeout -k 3 38 rpm -Uvh "$new.rpm" "$app.rpm"
files ""
rpm -V --noscripts "$new" "$app"
rpm -e --test "$app"
rpm -e --test "$app" "$new"
sha256sum -c preserve
safe
ids|cmp - before
changed=0
echo 'iris_upgrade=pass|installed=2|replaced=1|separate_removal=pass|stock_plugin=preserved|services=unchanged'
