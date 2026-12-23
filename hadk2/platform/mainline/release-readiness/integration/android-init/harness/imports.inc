# Only the branch which runs the two unprivileged Android processes.
g=1445
[ "$(cat /proc/$g/comm)" = init ] && [ "$(awk '{print $22}' /proc/$g/stat)" = 1426 ] ||exit 70
input=/proc/$g/root
# Source mounts live only in this detached mount namespace. LXC receives
# fixed plain paths, never /proc/<pid>/root or an Android writable tree.
imports=$top/ram/inputs
mkdir "$imports"
read_dir(){
 src=$1; target=$2
 [ -d "$src" ] && [ ! -L "$src" ] ||exit 72
 dest=$imports/$target
 mkdir -p "$dest" "$copy/$target"
 mount --bind "$src" "$dest"
 mount -o remount,bind,ro,nodev,nosuid "$dest"
 [ "$(stat -Lc %d:%i "$src")" = "$(stat -Lc %d:%i "$dest")" ]
 outopts=$(findmnt -nro OPTIONS --mountpoint "$dest")
 case ",$outopts," in *,ro,*) ;;*)exit 73;;esac
 printf 'lxc.mount.entry = %s %s none bind,ro,nosuid,nodev 0 0\n' "$dest" "$target" >> "$config"
}
echo 'lxc.init.uid = 1000' >> "$config"
echo 'lxc.init.gid = 1000' >> "$config"
for dir in system vendor dev/__properties__;do read_dir "$input/$dir" "$dir";done
for k in runtime i18n tzdata art vndk.current vndk.v32;do
 p=$input/apex/com.android.$k
 if [ "$k" = vndk.v32 ];then
   [ "$(stat -Lc %d:%i "$p")" = "$(stat -Lc %d:%i "$input/apex/com.android.vndk.current")" ]
   p=$input/apex/com.android.vndk.current
 fi
 read_dir "$p" "apex/com.android.$k"
done
for n in qcom-battmgr-bat qcom-battmgr-wls qcom-battmgr-usb ucsi-source-psy-pmic_glink.ucsi.01;do
 p=$(realpath "/sys/class/power_supply/$n")
 case "$p" in /sys/devices/*/power_supply/"$n") ;;*)exit 74;;esac
 read_dir "$p" "sys/class/power_supply/$n"
 echo "power_input=$n|type=$(cat "$p/type")|ro=1"
done
mkdir -p "$copy/linkerconfig" "$copy/data" "$copy/dev/socket" "$copy/odm" "$copy/mnt" "$copy/storage"
ln -s /system/etc "$copy/etc"
ln -s /system/product "$copy/product"
cp "$input/linkerconfig/ld.config.txt" "$copy/linkerconfig/ld.config.txt"
cp "$top/dispatch" "$copy/bin/dispatch"
cp "$top/health.sh" "$copy/health.sh"
for app in id head sleep tail sort touch tr sed basename dirname;do ln -s busybox "$copy/bin/$app";done
chmod 755 "$copy/bin/dispatch"
chmod 644 "$copy/health.sh" "$copy/guest.sh" "$copy/linkerconfig/ld.config.txt" "$copy/candidate.sha256"
chmod 755 "$copy" "$copy/bin" "$copy/proc" "$copy/sys" "$copy/dev" "$copy/apex" "$copy/linkerconfig" "$copy/mnt" "$copy/odm" "$copy/storage" "$copy/sys/class" "$copy/sys/class/power_supply"
touch "$copy/evidence/isolated" "$copy/evidence/health.enabled"
chmod 444 "$copy/evidence/isolated" "$copy/evidence/health.enabled"
chown 1000:1000 "$copy/dev/socket" "$copy/evidence" "$copy/data" "$copy/tmp"
chmod 700 "$copy/dev/socket" "$copy/evidence" "$copy/data" "$copy/tmp"
for n in null zero random urandom;do
 touch "$copy/dev/$n"
 printf 'lxc.mount.entry = /dev/%s dev/%s none bind,nosuid,noexec 0 0\n' "$n" "$n" >>"$config"
done
mkdir "$imports/bus"
mount -t binder -o max=5,nosuid,noexec binder "$imports/bus"
[ "$(findmnt -rn -o FSTYPE --mountpoint "$imports/bus")" = binder ]
chmod 600 "$imports/bus/binder-control"
for n in binder hwbinder vndbinder;do
 node=$imports/bus/$n
 [ -c "$node" ] && [ ! -L "$node" ] ||exit 77
 for peer in "$input/dev/binder" "$input/dev/hwbinder" "$input/dev/vndbinder";do
   [ -c "$peer" ] ||exit 77
   [ "$(stat -Lc %t:%T "$node")" != "$(stat -Lc %t:%T "$peer")" ] ||exit 78
   [ "$(stat -Lc %d "$node")" != "$(stat -Lc %d "$peer")" ] ||exit 79
 done
 chmod 600 "$node";chown 1000:1000 "$node"
 touch "$copy/dev/$n"
 printf 'lxc.mount.entry = %s dev/%s none bind,nosuid,noexec 0 0\n' "$node" "$n" >>"$config"
 stat -Lc "private_node=$n|id=%t:%T|mount=%d|ino=%i" "$node"
 stat -Lc "public_node=$n|id=%t:%T|mount=%d|ino=%i" "$input/dev/$n"
done
# Preserve the actual pre-existing sensor override as a separate, read-only
# file before applying all 41 hardware policy mounts.
echo 'lxc.mount.entry = /run/marble-halium-sensors/sscrpcd.rc vendor/etc/init/vendor.sensors.sscrpcd.rc none bind,ro 0 0' >> "$config"
echo "health_inputs=ready|uid=1000|private_binder=3|shared_control=0"
