set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
find /usr/share/marble-* /usr/libexec/marble-* /var/lib/marble-halium/hwc2/assets /run/marble-hwc2-prepare /run/marble-halium-camera -name '*.ko' -type f -exec "$PROBE" '{}' +
echo "modules=$(wc -l < /proc/modules)"
