[ "$(rpm -q adaptation-marble-halium-gnss)" = adaptation-marble-halium-gnss-0.1-56.10.1.aarch64 ]
rpm -V adaptation-marble-halium-gnss geoclue-provider-hybris-binder
unit=marble-official-gnss.service
systemctl is-active --quiet "$unit"
[ "$(systemctl show "$unit" -p Result --value)" = success ]
[ "$(systemctl show "$unit" -p NRestarts --value)" = 0 ]
[ "$(systemctl show "$unit" -p UnitFileState --value)" = enabled ]
main=$(systemctl show "$unit" -p MainPID --value)
for app in android.hardware.gnss-aidl-service-qti loc_launcher; do
 p=$(pidof "$app")
 case "$p" in ''|*' '*) exit 1;; esac
 cmp -s /proc/$main/cgroup /proc/$p/cgroup
 [ "$(awk '/^Uid:/ {print $2}' /proc/$p/status)" = 1021 ]
 [ "$(awk '/^NoNewPrivs:/ {print $2}' /proc/$p/status)" = 1 ]
 [ "$(awk '/^Seccomp:/ {print $2}' /proc/$p/status)" = 2 ]
 [ "$(readlink /proc/$p/ns/net)" = "$(readlink /proc/1/ns/net)" ]
 printf 'gnss_process=ready|name=%s|pid=%s|uid=1021|seccomp=2|host-net=yes\n' "$app" "$p"
done
/usr/libexec/marble-official/busybox timeout -k 2 6 lxc-attach -n android --clear-env -- /system/bin/lshal -i --types=b 2>/dev/null | grep -Fx 'android.hardware.gnss@2.1::IGnss/default'
[ "$(dbus-send --system --reply-timeout=2500 --print-reply --dest=net.connman /net/connman/technology/gps net.connman.Technology.GetProperties | awk '/string "Powered"/ {getline; print $NF}')" = false ]
grep -Fxq 'enabled=false' /var/lib/location/location.conf
address=unix:path=/run/user/100000/dbus/user_bus_socket
owner() { runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="$address" XDG_RUNTIME_DIR=/run/user/100000 "$@"; }
owner dbus-send --session --reply-timeout=6000 --print-reply --dest=org.freedesktop.Geoclue.Providers.Hybris /org/freedesktop/Geoclue/Providers/Hybris org.freedesktop.Geoclue.GetStatus | grep -F 'int32 1'
geo=$(owner systemctl --user show geoclue-providers-hybris.service -p MainPID --value)
[ "$geo" -gt 0 ]
tr '\000' '\n' < /proc/$geo/environ | grep -Fx 'GEOCLUE_HYBRIS_DISABLE_AIDL=1'
grep -Fq '/usr/libexec/marble-official/gnss/geoclue-gnss-hidl-discovery.so' /proc/$geo/maps
[ ! -e /run/user/100000/systemd/user/geoclue-providers-hybris.service.d/95-marble-test-hidl.conf ]
[ -z "$(cat /sys/class/rtc/rtc0/wakealarm)" ]
printf 'gnss_cold_gates=ready|backend=hidl-2.1|autostart=yes|provider=stock|gps=off|fix=not-accepted|boot_id=%s\n' "$(cat /proc/sys/kernel/random/boot_id)"
