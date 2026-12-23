#!/bin/sh
# Executed in the detached mount/network view of a staged policy, never on its own.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
top=$1
case "$top" in /run/mbl-estage.????????) ;;*)exit 47;;esac
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(findmnt -nro FSTYPE --mountpoint "$top/ram")" = tmpfs ]
mount --make-rprivate /
bb=/usr/libexec/marble-official/busybox
g=1445
[ "$(awk '{print $22}' /proc/$g/stat)" = 1426 ]
[ "$(readlink /proc/$g/exe)" = /system/bin/init ]
in=/proc/$g/root
view=$top/ram/try/view
pkg=$view/usr/share/marble-init-policy
out=$view/run/marble-halium/hardware-policy
[ ! -e /run/marble-halium/hardware-policy ]
echo "80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db  $pkg/candidate.sha256" |sha256sum -c -
echo "a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  $bb" |sha256sum -c -
(cd "$out";"$bb" sha256sum -s -c "$pkg/candidate.sha256")
(cd "$in";"$bb" sha256sum -s -c "$top/input.sha256")
mode=$(cat "$top/mode")
case "$mode" in preflight|events|health|missing|stock|named);;*)exit 48;;esac
echo "stage2=$mode|policy=9|files=41|checked_inputs=16"
r=$top/ram/stage2
mkdir "$r"
cd "$r"
mkdir -p dev/socket dev/pts dev/__properties__ proc sys/fs sys/class/power_supply tmp data/property .prior bin \
 system/etc/init/hw system/bin/bootstrap system/system_ext/etc/init product/etc/init vendor/etc/init vendor/bin/hw \
 odm/etc/init mnt storage evidence linkerconfig/default linkerconfig/bootstrap apex sbin local-kernel/kernel local-kernel/vm
cp "$bb" bin/busybox
for x in awk cat cut echo find grep head id ls mkdir readlink sed sh sha256sum sleep sort stat tail test touch tr wc;do ln -s busybox "bin/$x";done
cp "$top/preflight.sh" "$top/observe.sh" "$top/measure.sh" "$top/mode" "$top/input.sha256" .
while read -r h key;do
 [ ! -L "$in/$key" ] && [ -f "$in/$key" ] ||exit 49
 cp "$in/$key" "$key"
done < input.sha256
"$bb" sha256sum -s -c input.sha256
cp linkerconfig/ld.config.txt linkerconfig/bootstrap/
cp linkerconfig/ld.config.txt linkerconfig/default/
cp linkerconfig/ld.config.txt system/etc/ld.stage2.txt
ln -s /system/etc etc
ln -s /system/system_ext system_ext
ln -s /vendor system/vendor
ln -s /apex/com.android.runtime/bin/linker64 system/bin/linker64
for t in getprop setprop;do ln -s toolbox system/bin/$t;done
for t in mkdir find grep head mount;do ln -s toybox system/bin/$t;done
# Reuse the exact emitted shell and service declarations. No shipped executable for slots or IPA.
cp "$out/system/bin/on-post-data.sh" system/bin/
for f in ipacm.rc android.hardware.boot@1.2-service.rc;do cp "$out/vendor/etc/init/$f" vendor/etc/init/;done
health=vendor/etc/init/android.hardware.health@2.1-service.rc
case "$mode" in
 stock)
  cp "$in/$health" "$health"
  echo "aa3631c26bbb5468694bc52928f0be2667ab0958629a7914bed9e8ec28dc0b3c  $health" |sha256sum -c -
  ;;
 missing) ;;
 *) cp "$out/$health" "$health";;
esac
[ ! -e system/bin/bootctl ] && [ ! -e vendor/bin/ipacm ] && [ ! -e dev/block ]
! grep -Eq '^[[:space:]]*bootctl([[:space:]]|$)' system/bin/on-post-data.sh ||exit 50
# The coldboot event is supplied by the fixture. No ueventd or device enumeration.
rc=system/etc/init/hw/init.rc
cat >"$rc" <<'RC'
on early-init
    copy /system/etc/ld.stage2.txt /linkerconfig/ld.config.txt
    chmod 0644 /linkerconfig/ld.config.txt
    setprop ro.cold_boot_done true
    write /evidence/early 1

on init
    write /evidence/initialized 1
RC
case "$mode" in health|missing|stock|named)
 cp "$top/diagnostic" bin/diagnostic
 echo '    start stage2-logs' >>"$rc"
 echo "    start hwservicemanager" >>"$rc"
 cat >system/etc/init/log.rc <<'LOGRC'
service stage2-logs /bin/diagnostic
    user system
    group system
    oneshot
    disabled
    socket logdw dgram 0666 system system
LOGRC
 # Preserve the manager's UID and groups without any critical/onrestart side effects.
 awk '/^service hwservicemanager /||/^    (user |group |disabled$)/{print}' "$out/system/etc/init/hwservicemanager.rc" > system/etc/init/hwservicemanager.rc
 echo '    oneshot' >>system/etc/init/hwservicemanager.rc
 ;;
esac
base=$out/system/etc/init/hw/init.rc
awk '/^on late-init$/{f=1} f&&/^on fs$/{exit} f{print}' "$base" >>"$rc"
[ "$(grep -c '^    trigger ' "$rc")" = 6 ]
cat >>"$rc" <<'RC'

on post-fs-data
    write /evidence/entered 1
    wait /evidence/release 6
RC
grep -E '^    mkdir /data/(vendor_de|vendor|system) ' "$base" >>"$rc"
echo '    mkdir /data/vendor/ipa 0770 radio radio' >>"$rc"
awk '/^on firmware_mounts_complete$/{print;getline;print}' "$base" >>"$rc"
echo '    write /evidence/firmware 1' >>"$rc"
# No vndk-detect or other donor init actions. All /data paths start empty.
awk '/^on post-fs-data$/{f=1} f&&NF==0{exit} f{print}' "$out/system/etc/init/init.halium.rc" >system/etc/init/init.halium.rc
[ "$(wc -l <system/etc/init/init.halium.rc)" = 8 ]
grep -Fxq '    exec - root -- /system/bin/on-post-data.sh' system/etc/init/init.halium.rc
grep -Fxq '    rm /dev/.booting' "$rc"
touch dev/.coldboot_done dev/kmsg dev/null dev/zero dev/random dev/urandom local-kernel/bootconfig
# Copy just the two exact selectors. Never mirror the raw boot command line.
for k in androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=ukee;do
 for f in /proc/cmdline "$in/proc/cmdline";do
  [ "$(tr ' ' '\n' < "$f" |grep "^${k%=*}=")" = "$k" ] ||exit 55
 done
 printf '%s ' "$k" >>local-kernel/cmdline
done
echo >>local-kernel/cmdline
for key in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do
 cat "/proc/sys/$key" > "local-kernel/$key"
done
for n in binder hwbinder vndbinder;do touch "dev/$n";done
for n in runtime i18n tzdata art vndk.current vndk.v32;do mkdir -p "apex/com.android.$n";done
shared="odm/etc/vintf system/lib64 system/etc/selinux system/etc/vintf system/system_ext/etc/selinux system/system_ext/lib64 vendor/lib64 vendor/etc/selinux vendor/etc/vintf"
for d in $shared;do mkdir -p "$d";done
for n in qcom-battmgr-bat qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do mkdir -p "sys/class/power_supply/$n";done
# Only while creating the subordinate user namespace, no donor account data.
mkdir -p usr/bin usr/sbin usr/lib64 lib64 lib
for f in usr/bin/unshare usr/bin/newuidmap usr/bin/newgidmap usr/sbin/capsh usr/lib64/libcap.so.2 lib64/libc.so.6 lib/ld-linux-aarch64.so.1;do
 cp -L "/$f" "$f"
done
echo 'root:x:0:0::/:/bin/sh' >system/etc/passwd
echo 'root:x:0:' >system/etc/group
for f in subuid subgid;do grep -Fx root:500000:200000 /etc/"$f" >system/etc/"$f";done
find . -type d -exec chmod 755 {} +
find . -type f -exec chmod 644 {} +
[ ! -f bin/diagnostic ] ||chmod 755 bin/diagnostic
chmod 700 data/property local-kernel
chmod 600 dev/kmsg
chmod 755 usr/bin/* usr/sbin/* lib/* bin/busybox system/bin/init system/bin/bootstrap/linker64 system/bin/sh system/bin/toybox system/bin/toolbox \
 system/bin/on-post-data.sh system/bin/hwservicemanager system/bin/lshal vendor/bin/hw/android.hardware.health@2.1-service
[ -z "$(find . -type b -o -type c -o -type s)" ]
# Before the first bind. Never chown any donor or host mount.
[ -z "$(awk -v p="$r/" 'index($5,p)==1{print $5}' /proc/self/mountinfo)" ]
find . ! -type l -exec chown 500000:500000 {} +
chown 501000:501000 evidence
mount --bind "$r" "$r"
cd /;cd "$r"
mount --bind "$r/apex" "$r/apex"
mount --bind "$r/linkerconfig" "$r/linkerconfig"
ro(){
 src=$1;dst=$2
 [ -d "$src" ] && [ ! -L "$src" ] && [ -d "$dst" ] && [ ! -L "$dst" ] ||exit 52
 mount --bind "$src" "$dst"
 mount -o remount,bind,ro,nodev,nosuid "$dst"
 [ "$(stat -Lc %d:%i "$src")" = "$(stat -Lc %d:%i "$dst")" ]
 case ",$(findmnt -nro OPTIONS --mountpoint "$dst")," in *,ro,*) ;;*)exit 53;;esac
}
for d in $shared;do ro "$in/$d" "$d";done
for v in c2_manifest_vendor.xml c2_manifest_vendor_audio.xml;do
 file=vendor/etc/vintf/manifest/$v
 [ -f "$in/$file" ] && [ ! -L "$in/$file" ] && [ ! -L "$file" ]
 case "$v" in
 c2_manifest_vendor.xml) src=/etc/marble-halium/codec2-software/vendor.xml;;
 c2_manifest_vendor_audio.xml) src=/etc/marble-halium/codec2-software/vendor-audio.xml;;
 esac
 [ "$(stat -Lc %d:%i "$src")" = "$(stat -Lc %d:%i "$in/$file")" ] ||exit 72
 mount --bind "$src" "$file"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$file"
done
sha256sum -c - <<'CHECKS'
771347ed8eeeca22ed98f490be200b4fb4fa37ad79a3ee0e7cba5e1ad0ee297d  odm/etc/vintf/manifest_marble.xml
d0a78aa9cc0d093ef76dbbcc2892e24ce265b0778f809f20bcc6388d86d8de24  vendor/etc/vintf/manifest_ukee.xml
d79a8058bf0dd9d4cf7bf65f6ef2f47c3fd9452e641ebc746465d619aabb509c  vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
7fedb74ae434b4a38b89f277d220b298443d4fd08c937fba7fff98e5629652b4  vendor/etc/vintf/manifest/c2_manifest_vendor.xml
7ce9cba4efb716cca2b5c4716b1ebf4ee5a7f3cdd3dd8679c6c90bd094a0ac02  vendor/etc/vintf/manifest/c2_manifest_vendor_audio.xml
796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
CHECKS
for n in runtime i18n tzdata art vndk.current vndk.v32;do
 path=$n
 if [ "$n" = vndk.v32 ];then
  path=vndk.current
  [ "$(stat -Lc %d:%i "$in/apex/com.android.$n")" = "$(stat -Lc %d:%i "$in/apex/com.android.$path")" ]
 fi
 ro "$in/apex/com.android.$path" "apex/com.android.$n"
done
for n in null zero random urandom;do
 mount --bind /dev/$n "dev/$n"
 mount -o remount,bind,nosuid,noexec "dev/$n"
done
if [ "$mode" != events ] && [ "$mode" != preflight ];then
 for n in qcom-battmgr-bat qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do
  p=$(realpath /sys/class/power_supply/"$n")
  case "$p" in /sys/devices/*/power_supply/"$n");;*)exit 54;;esac
  ro "$p" "sys/class/power_supply/$n"
 done
 if [ "$mode" = named ];then
  ln -s qcom-battmgr-bat sys/class/power_supply/battery
  [ "$(stat -Lc %d:%i sys/class/power_supply/battery)" = "$(stat -Lc %d:%i sys/class/power_supply/qcom-battmgr-bat)" ]
  echo "battery_link=1|only=private"
 fi
 bus=$top/ram/s2binder
 mkdir "$bus"
 mount -t binder -o max=5,nosuid,noexec binder "$bus"
 [ "$(findmnt -rn -o FSTYPE --mountpoint "$bus")" = binder ]
 for n in binder hwbinder vndbinder;do
  [ -c "$bus/$n" ] && [ ! -L "$bus/$n" ]
  for peer in "$in/dev/binder" "$in/dev/hwbinder" "$in/dev/vndbinder";do
   [ "$(stat -Lc %t:%T "$bus/$n")" != "$(stat -Lc %t:%T "$peer")" ]
   [ "$(stat -Lc %d "$bus/$n")" != "$(stat -Lc %d "$peer")" ]
  done
  chmod 600 "$bus/$n";chown 501000:501000 "$bus/$n"
  mount --bind "$bus/$n" "dev/$n"
  stat -Lc "local_node=$n|id=%t:%T|dev=%d|owner=%u" "dev/$n"
  stat -Lc "public_node=$n|id=%t:%T|dev=%d|owner=%u" "$in/dev/$n"
 done
else
 rm dev/binder dev/hwbinder dev/vndbinder
fi
echo "outer_uidns=$(readlink /proc/self/ns/user)|mount=$(readlink /proc/self/ns/mnt)"
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
for f in system/etc/init/hw/*.rc system/etc/init/*.rc vendor/etc/init/*.rc system/bin/on-post-data.sh;do sha256sum "$f";done
ulimit -c 0
REAP_SCRIPT
head -25 "$top/ram/control" |cut -c1-192
[ ! -f evidence/report ] ||cat evidence/report
[ ! -f evidence/logd ] ||grep -vF '|DEBUG|' evidence/logd |tail -70
for t in early initialized entered release firmware done;do
 if [ -f "evidence/$t" ];then echo "marker=$t|$(head -c 28 "evidence/$t")";fi
done
grep -E 'second stage started|SetupMountNamespaces done|processing action .(post-fs-data|firmware_mounts_complete|late-init)|on-post-data.sh|hwservicemanager|health-hal-2-1|stage2-logs|interface_start|restarting|Could not execv|<2>init' dev/kmsg |cut -c1-192|tail -38
if [ "$(cat evidence/done 2>/dev/null||:)" != ok ];then
 [ ! -f evidence/issue ] ||tail -8 evidence/issue|cut -c1-190
 if [ -f dev/kmsg ];then grep -Ev "#[0-9]+ pc |Couldn.t load property|Overriding previous property|product property|^<6>selinux" dev/kmsg | tail -37 |cut -c1-200;fi
 exit 59
fi
[ -z "$(awk '$1=="Uid:"&&$2>=500000&&$2<565536{print FILENAME}' /proc/[0-9]*/status 2>/dev/null||:)" ] ||exit 60
(cd "$out";"$bb" sha256sum -s -c "$pkg/candidate.sha256")
echo "private_exit=clean|policy=verified|test_users=0|host_properties=absent"
