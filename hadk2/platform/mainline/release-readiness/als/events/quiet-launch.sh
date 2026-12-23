set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 6000000 ]
for job in /run/marble-light-package.* /run/marble-als-live.* /run/marble-alscc.* /run/marble-usbcc.*;do
 [ ! -e "$job" ] ||exit 1
done
space=$(mktemp -d /run/marble-light-package.XXXXXXXX)
trap 'rmdir "$space/ram" 2>/dev/null || :; rm -f "$space/recipe"; rmdir "$space"' EXIT
mkdir "$space/ram"
cat > "$space/recipe" <<'BODY'
RECIPE_PLACEHOLDER
BODY
rc=0
/usr/libexec/marble-official/busybox timeout -k 7 385 taskset -c 0 nice -n 19 unshare --mount --propagation private --fork --kill-child sh "$space/recipe" "$space" ||rc=$?
rmdir "$space/ram"
rm -f "$space/recipe"
rmdir "$space"
trap - EXIT
[ ! -e "$space" ]
echo "transfer_cleaned=yes|rc=$rc"
exit "$rc"
