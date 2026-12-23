set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
systemctl is-active --quiet marble-halium-sensor-hal.service
pid=$(pidof sensorfwd)
rpm -V libgbinder
/usr/libexec/marble-official/busybox timeout -k 1 7 "$PROBE" </dev/null
[ "$pid" = "$(pidof sensorfwd)" ]
