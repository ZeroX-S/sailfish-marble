# Append to the service preflight after the common safety checks.
[ "$previous" = 10901 ] && [ "$(awk '{print $22}' /proc/10901/stat)" = 7907478 ] ||exit 11
check "$new"
pkg=adaptation-marble-sensor-inventory
[ "$(rpm -q --qf '%{SHA1HEADER}' "$pkg")" = 1be8125f656072e49037e80bc891b90269cf0505 ]
rpm -V --noscripts "$pkg"
rpm -e --test --noscripts --notriggers "$pkg"
[ "$(prop NeedDaemonReload)" = no ]
[ "$(prop DropInPaths)" = "/usr/lib/systemd/system/$unit.d/90-marble-sensor-hal.conf /usr/lib/systemd/system/$unit.d/$drop" ]
[ "$(ssu-sysinfo -f|grep -cx Feature_LightSensor)" = 1 ]
inventory(){
 busctl --system --auto-start=no --timeout=2 call com.nokia.SensorService /SensorManager local.SensorManager availableSensorPlugins
}
goodix=/sys/bus/spi/drivers/goodix-berlin-spi/spi0.0/power/wakeup
[ "$(cat "$goodix")" = enabled ]
stock=$(inventory)
echo "before=$stock"
case "$stock" in 'as 15 '*) ;; *) exit 10;;esac
expected='as 9 "accelerometersensor" "alssensor" "compasssensor" "gyroscopesensor" "magnetometersensor" "orientationsensor" "proximitysensor" "rotationsensor" "stepcountersensor"'
undo_inventory(){
 rpm -V --noscripts "$pkg" && rpm -e --noscripts --notriggers "$pkg" ||return 1
 ctl reset-failed "$unit" ||:
 "$bb" timeout -k 2 50 systemctl restart "$unit" ||return 1
 sleep 3
 check "$new" && [ "$(inventory)" = "$stock" ] ||return 1
 echo 'rollback=original-sensor-list|light=preserved'
}
[ "$mode" = apply-profile ]
[ "$preserve" = "$(others)" ]
safety ||exit 22
trap 'rc=$?; trap - EXIT HUP TERM INT; if ! undo_inventory;then echo "profile_recovery_failed=1";exit 91;fi;exit "$rc"' EXIT
trap 'exit 61' HUP TERM INT
"$bb" timeout -k 2 50 systemctl restart "$unit"
sleep 3
check "$new" ||exit 32
[ "$p" != "$previous" ]
newpid=$p
sleep 2
check "$new" ||exit 33
[ "$newpid" = "$p" ] && [ "$(prop NRestarts)" = 0 ] ||exit 34
list=$(inventory)
echo "after=$list"
[ "$list" = "$expected" ]
! grep -q 'libhybriswakeupadaptor' /proc/"$newpid"/maps ||exit 35
[ "$(cat "$goodix")" = enabled ]
trap - EXIT HUP TERM INT
echo "activated=$unit|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(ctl --failed --no-legend|wc -l)|goodix=$(cat "$goodix")"
[ "$preserve" = "$(others)" ]
echo 'preserved=11|boot=unchanged'
