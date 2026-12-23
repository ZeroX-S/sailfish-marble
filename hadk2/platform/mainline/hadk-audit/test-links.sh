#!/bin/sh
# PROBE is the privately uploaded helper, run as the normal owner with no UI.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
tmp=$(mktemp -d /run/marble-linkage.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
bb=/usr/libexec/marble-official/busybox
install -m 0755 "$PROBE" "$tmp/verify"
chmod 0711 "$tmp"
display=$(pidof lipstick)
power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)
rpm -V --noscripts qt5-qpa-hwcomposer-plugin
packages=$(rpm -qa --qf '%{NAME}\n' |grep '^libhybris'|sort)
rpm -V --noscripts $packages
{
 rpm -ql $packages | grep -E '^/usr/lib64/.+\.so(\.[0-9.]+)?$'|sort -u
 echo /usr/lib64/qt5/plugins/platforms/libhwcomposer.so
} > "$tmp/targets"
while IFS= read -r f;do
 [ ! -L "$f" ] || continue
 [ -f "$f" ] || exit 1
 rc=0
 "$bb" timeout -k 1 5 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/nonexistent "$tmp/verify" "$f" </dev/null || rc=$?
 echo "result|$f|$rc"
done < "$tmp/targets"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
[ "$display" = "$(pidof lipstick)" ]
echo "display_process_unchanged=$display|before=$power|after=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
