#!/bin/sh
# One PID namespace with no host Binder, sysfs tree, input, media, user
# storage, shared property socket, real alarms or writable power attributes.
set -eu
[ "$$" = 1 ]
case "$PWD" in /run/mbl-health.????????) ;;*)exit 21;;esac
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(readlink /proc/1/ns/net)" != "$(readlink /proc/self/ns/net)" ]
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
mount --make-rprivate /
bb=/usr/libexec/marble-official/busybox
"$bb" hostname marble-ih-test
g=$1
case "$g" in 1445) ;;*)exit 22;;esac
input=/proc/$g/root
case "$2" in check|bare|battery|full|canonical|dual|deferred|named|split) ;;*)exit 23;;esac
mode=$2
mkdir lab
mount -t tmpfs -o size=24m,nosuid,nodev,mode=0700 tmpfs lab
r=$PWD/lab/root
mkdir "$r"
umask 022
export LC_ALL=C
chmod 755 "$r"
mkdir -p "$r/apex" "$r/linkerconfig" "$r/system" "$r/vendor" "$r/proc" "$r/dev/socket" "$r/dev/__properties__" "$r/dev/binderfs" "$r/sys/class/power_supply" "$r/data" "$r/tmp" "$r/bin" "$r/mnt" "$r/odm" "$r/storage"
mkdir -m 1777 "$r/data/local"
ln -s /system/etc "$r/etc"
ln -s /system/system_ext "$r/system_ext"
ln -s /system/product "$r/product"
readonly_dir(){
 src=$1;dst=$2
 [ -d "$src" ] && [ ! -L "$src" ] ||exit 25
 mkdir -p "$dst"
 mount --bind "$src" "$dst"
 mount -o remount,bind,ro,nosuid,nodev "$dst"
 opts=$(findmnt -rn -o OPTIONS --mountpoint "$dst")
 [ "$(stat -Lc %d:%i "$src")" = "$(stat -Lc %d:%i "$dst")" ] || { echo "bind_mismatch=$src";exit 61; }
 case ",$opts," in *,ro,*) ;;*)exit 26;;esac
}
for part in system vendor dev/__properties__; do
 readonly_dir "$input/$part" "$r/$part"
done
for k in runtime i18n tzdata art vndk.current vndk.v32;do
 item=$input/apex/com.android.$k
 src=$item
 if [ "$k" = vndk.v32 ];then
  src=$input/apex/com.android.vndk.current
  [ "$(stat -Lc %d:%i "$item")" = "$(stat -Lc %d:%i "$src")" ] ||exit 61
 fi
 readonly_dir "$src" "$r/apex/com.android.$k"
done
cp "$input/linkerconfig/ld.config.txt" "$r/linkerconfig/"
chmod 644 "$r/linkerconfig/ld.config.txt"
# The VNDK version is a nested mount. Require the exact opened directory.
echo "6580d0165d851ad56c9ca2f59d1011700602bb7c4c1eb42a679d6b885d83a94e  $r/apex/com.android.vndk.v32/lib64/libbase.so" |sha256sum -c -
echo "de69459c1ffb5f0964a8361e96b83f0ac6e97449a5fba31687a464b9259ea83f  $r/linkerconfig/ld.config.txt" |sha256sum -c -
for n in null zero urandom random;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
mount -t proc -o ro,nosuid,nodev,noexec proc "$r/proc"
set -- "$r"/proc/[0-9]*
[ "$#" -lt 12 ]
[ ! -e "$r/proc/$g" ]
mount -t binder -o max=5,nosuid,noexec binder "$r/dev/binderfs"
[ "$(findmnt -rn -o FSTYPE --mountpoint "$r/dev/binderfs")" = binder ]
for n in binder hwbinder vndbinder;do
 node="$r/dev/binderfs/$n"
 [ -c "$node" ] && [ ! -L "$node" ] ||exit 27
 for peer in /dev/binder /dev/hwbinder /dev/vndbinder "$input/dev/binder" "$input/dev/hwbinder" "$input/dev/vndbinder";do
  [ "$(stat -Lc %t:%T "$node")" != "$(stat -Lc %t:%T "$peer")" ] ||exit 28
  [ "$(stat -Lc %d "$node")" != "$(stat -Lc %d "$peer")" ] ||exit 29
 done
 chmod 0666 "$node"
 ln -s "binderfs/$n" "$r/dev/$n"
 stat -Lc "private=$n|node=%t:%T|mount=%d|ino=%i" "$r/dev/$n"
done
chmod 0600 "$r/dev/binderfs/binder-control"
for f in /dev/block /dev/snd /dev/input /dev/dri /dev/kmsg /dev/alarm /dev/rtc0 /dev/socket/property_service /dev/socket/logdw /sys/power /run/dbus;do
 [ ! -e "$r$f" ] && [ ! -L "$r$f" ] ||exit 30
done
(
 cd "$r"
 sha256sum -c - <<'SUM'
e1fe0a0138d77f0e131cd10ef5546afcff20f34d3a055f1aa079fb6d7aa0ec62  system/bin/hwservicemanager
5c9244487f50faa0a10d67e5bff097452afb0a340e24044e4a7774bca12f446d  system/bin/lshal
4a582bc4b87ca3cbe82efc1c71d88a2588b52f304d61836e1203e958d37e3e03  vendor/bin/hw/android.hardware.health@2.1-service
796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
d79a8058bf0dd9d4cf7bf65f6ef2f47c3fd9452e641ebc746465d619aabb509c  vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
d3480759cf930f681617ddf3ceb5dd49b8782c945c2259cf95d3480d0d168a60  apex/com.android.runtime/bin/linker64
SUM
)
echo "uptime_before=$(cut -d" " -f1 /proc/uptime)"
echo "scope=$mode|cpu=0|net=lo|private_proc=1|real_binder=0|control_sockets=0|alarm_node=0|kmsg=0"
# Only read-only bindings of power_supply directory nodes. No supplies at all in bare.
if [ "$mode" != check ] && [ "$mode" != bare ];then
 for item in /sys/class/power_supply/*;do
  case "$(basename "$item")" in
   qcom-battmgr-bat) :;;
   qcom-battmgr-wls|qcom-battmgr-usb|ucsi-source-psy-pmic_glink.ucsi.01) [ "$mode" != battery ] ||continue;;
   *) continue;;
  esac
  src=$(realpath "$item")
  case "$src" in /sys/devices/*/power_supply/*) ;;*)exit 31;;esac
  final=$(basename "$item")
  if [ "$mode:$final" = named:qcom-battmgr-bat ];then final=battery;fi
  readonly_dir "$src" "$r/sys/class/power_supply/$final"
  echo "supply=$(basename "$item")|type=$(cat "$item/type")|ro=1|dst=$final"
 done
fi
case "$mode" in
 canonical|dual)
  sys=$r/sys/class/power_supply
  [ ! -e "$sys/battery" ] && [ ! -L "$sys/battery" ] ||exit 62
  ln -s qcom-battmgr-bat "$sys/battery"
  [ "$(stat -Lc %d:%i "$sys/battery/capacity")" = "$(stat -Lc %d:%i /sys/class/power_supply/qcom-battmgr-bat/capacity)" ]
  echo "alias=battery|inode=real|capacity=$(cat "$sys/battery/capacity")";;
esac
cp "$bb" "$r/bin/busybox"
chmod 755 "$r/bin/busybox"
ulimit -c 0
ulimit -t 8
# Do not limit virtual address space here. Android reserves sparse mappings.
# All programs run unprivileged with no capabilities, on this one CPU only.
actor(){
 exec env -i LANG=C PATH=/system/bin:/vendor/bin:/bin ANDROID_ROOT=/system ANDROID_DATA=/data ANDROID_ART_ROOT=/apex/com.android.art ANDROID_I18N_ROOT=/apex/com.android.i18n ANDROID_TZDATA_ROOT=/apex/com.android.tzdata \
   /usr/sbin/capsh --drop=all --chroot="$r" --gid=1000 --groups=1000 --uid=1000 --no-new-privs --shell=/bin/busybox -- sh -c 'exec "$@"' client "$@"
}
(actor /system/bin/sh -c 'test -r /linkerconfig/ld.config.txt ||exit 92;echo "android_uid=$(id -u)|sdk=$(getprop ro.build.version.sdk)";grep -E "^Cap(Eff|Bnd)|^NoNewPrivs" /proc/self/status') > lab/actor.log 2>&1 || { head -6 lab/actor.log;exit 33; }
cat lab/actor.log
grep -Fxq 'android_uid=1000|sdk=32' lab/actor.log
grep -Eq '^CapEff:[[:space:]]+0+$' lab/actor.log
grep -Eq '^CapBnd:[[:space:]]+0+$' lab/actor.log
grep -Eq '^NoNewPrivs:[[:space:]]+1$' lab/actor.log
if [ "$mode" = check ];then echo 'private_fs=ready|hal_started=0';exit 0;fi
exec_body=./health.sh
. "$exec_body"
