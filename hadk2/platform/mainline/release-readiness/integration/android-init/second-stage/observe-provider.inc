# Only observe an already running Health service. No HIDL registration request.
path=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
v=/proc/$android/root
overlay=$h/health-capacity.so
stock=/run/marble-halium/root/$path
[ -f "$overlay" ] && [ ! -L "$overlay" ] && [ -f "$v/$path" ] && [ ! -L "$v/$path" ]
[ "$(stat -c %u:%g:%a:%s:%h "$overlay")" = 0:0:644:88192:1 ]
id=$(stat -c %d:%i "$overlay")
[ "$(stat -c %d:%i "$v/$path")" = "$id" ] && [ "$(stat -Lc %d:%i "$stock")" != "$id" ]
awk -v p="/$path" '$5==p{n++;if($6!~/^ro,/||$6!~/,nosuid/||$6!~/,nodev/||$6~/,noexec/)bad=1}END{exit n!=1||bad}' /proc/"$android"/mountinfo
echo "SOURCE_SHA  $stock
CAPACITY_SHA  $overlay
CAPACITY_SHA  $v/$path" |sha256sum -c - >/dev/null
echo "view=$path|ro=1|inode=$id|hash=CAPACITY_SHA"
attr=$v/dev/marble-health-qcom-battmgr-capacity
target=/sys/class/power_supply/qcom-battmgr-bat/capacity
[ -L "$attr" ] && [ "$(readlink "$attr")" = "$target" ]
[ "$(stat -Lc %i "$v$target")" = "$(stat -Lc %i "$target")" ]
[ ! -L "$v/sys/class/power_supply/battery" ] && [ ! -e "$v/sys/class/power_supply/battery" ]
bb=/usr/libexec/marble-official/busybox
kid=$("$bb" timeout -k 1 7 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -se <<'SUBJECT'
set -eu
export PATH=/system/bin
[ "$(getprop ro.boot.product.hardware.sku):$(getprop ro.boot.product.vendor.sku)" = marble:ukee ]
[ "$(getprop init.svc.health-hal-2-1)" = running ]
p=$(getprop init.svc_debug_pid.health-hal-2-1)
[ "$p" -gt 1 ] ||exit 71
[ "$(readlink /proc/$p/exe)" = /vendor/bin/hw/android.hardware.health@2.1-service ]
[ "$(stat -Lc %d:%i /dev/marble-health-qcom-battmgr-capacity)" = "$(stat -Lc %d:%i /sys/class/power_supply/qcom-battmgr-bat/capacity)" ]
[ "$(awk '{print $4}' /proc/$p/stat)" = 1 ]
echo "$p"
SUBJECT
)
case "$kid" in ''|0|1|*[!0-9]*)exit 72;;esac
active=
for child in $(cat /proc/"$android"/task/"$android"/children);do
 [ "$(awk '/^NSpid:/{print NF":"$3}' /proc/"$child"/status 2>/dev/null||:)" = "3:$kid" ] ||continue
 [ -z "$active" ] && [ "$(readlink /proc/$child/ns/pid)" = "$(readlink /proc/$android/ns/pid)" ] ||exit 73
 active=$child
done
[ -n "$active" ] && [ "$(awk '/^Uid:/{print $2}' /proc/"$active"/status)" = 1000 ]
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$active"/status
[ "$(stat -Lc %d:%i /proc/"$active"/exe)" = "$(stat -Lc %d:%i "$v/vendor/bin/hw/android.hardware.health@2.1-service")" ]
started=$(awk '{print $22}' /proc/"$active"/stat)
[ "$(awk '{print $4}' /proc/"$active"/stat)" = "$android" ]
# Convert Linux dev_t to the major:minor form reported by /proc/maps.
dev=${id%:*}
mapsdev=$(printf '%02x:%02x' "$(( (dev >> 8) & 4095 ))" "$(( (dev & 255) | ((dev >> 12) & 1048320) ))")
awk -v d="$mapsdev" -v id="${id#*:}" -v p="/$path" '$2~/x/&&$6==p {n++;if($4!=d||$5!=id)bad=1} END{exit n!=1||bad}' /proc/"$active"/maps
hw=$(stat -Lc %d:%i "$v/dev/hwbinder")
seen=0
for fd in /proc/"$active"/fd/*;do
 [ "$(stat -Lc %d:%i "$fd" 2>/dev/null||:)" != "$hw" ] ||seen=1
done
[ "$seen" = 1 ] && [ "$(awk '{print $22}' /proc/"$active"/stat)" = "$started" ]
[ "$(ct)" = "$token" ] && [ "$(lxc-info -n android -pH)" = "$android" ]
echo "capacity_provider=$kid|host=$active|start=$started|uid=1000|image=$id|hwbinder=$hw|link=direct|sku=marble:ukee"
