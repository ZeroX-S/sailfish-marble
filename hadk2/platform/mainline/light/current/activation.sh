#!/bin/sh
# A read-only, post-activation check suitable for this board package.
# This cannot start the service or wake the display.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
module=/usr/lib64/mce/modules
m=$(pidof mce)
case "$m" in ''|*[!0-9]*|0|1)exit 10;;esac
[ "$m" = "$(systemctl show mce.service -p MainPID --value)" ]
[ "$(systemctl show mce.service -p ActiveState --value)" = active ]
echo "boot=$boot|mce=$m|start=$(awk '{print $22}' "/proc/$m/stat")"
[ "$(rpm -q --qf '%{SHA1HEADER}' adaptation-marble-mce-display)" = 2c2c89528272bbe6ed9bf48c037e1128f34931c7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
rpm -V --noscripts mce adaptation-marble-mce-memory adaptation-marble-mce-display adaptation-marble-sensorfw-als
sha256sum -c - <<'FILES'
19c6a08aca4757ce259c811915a79c380e0ee4f8a9b74d78f95fa08ada4d4577  /usr/lib/systemd/system/mce.service.d/98-marble-display.conf
ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  /usr/lib/systemd/system/mce.service.d/99-marble-light.conf
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  /usr/libexec/marble-als/mce
cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8  /usr/lib64/marble-als/display.so
93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  /usr/lib64/mce/modules/marble-mempsi.so
75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96  /usr/lib64/mce/modules/display.so
FILES
pending=0
linked(){
 src=$1
 dst=$2
 testname=$3
 state=pending
 key=$(stat -Lc %d:%i "$src")
 if [ "$key" = "$(stat -Lc %d:%i "/proc/$m/$dst")" ] &&
    awk -v file="$src" -v alt="${dst#root}" -v ino="${key#*:}" '($6==file||$6==alt)&&$2~/x/&&$5==ino&&NF==6{n++}END{exit n!=1}' "/proc/$m/maps";then state=active
 else pending=$((pending+1));fi
 echo "piece=$testname|state=$state"
}
linked /usr/libexec/marble-als/mce exe policy
linked /usr/lib64/marble-als/display.so root/usr/lib64/mce/modules/display.so display
linked "$module/marble-mempsi.so" root/usr/lib64/mce/modules/marble-mempsi.so memory
psi=$(stat -Lc %d:%i /proc/"$m"/root/proc/pressure/memory)
watchers=0
for f in "/proc/$m/fd/"*;do
 [ "$(stat -Lc %d:%i "$f" 2>/dev/null||:)" != "$psi" ] ||watchers=$((watchers+1))
done
api(){ busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"; }
level=$(api get_memory_level)
echo "memory=$level|watchers=$watchers"
case "$level" in 's "normal"'|'s "warning"'|'s "critical"') ;;*)pending=$((pending+1));;esac
[ "$watchers" = 2 ] ||pending=$((pending+1))
echo "display=$(api get_display_status)|lock=$(api get_tklock_mode)|power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
[ "$(pidof mce)" = "$m" ] && [ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ] ||exit 14
echo "unmet=$pending|end=$boot"
[ "$pending" = 0 ] ||exit 3
