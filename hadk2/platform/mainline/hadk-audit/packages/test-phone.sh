#!/bin/sh
# Test the two packages with a private mount view and no service changes.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$boot"
bb=/usr/libexec/marble-official/busybox
w=$(mktemp -d /run/marble-hadk-rpm.XXXXXXXX)
trap 'cd /; rm -rf -- "$w"' EXIT
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
hw=adaptation-marble-ssu-devices-0.1-2.noarch.rpm
fw=adaptation-marble-iris-firmware-path-0.1-1.noarch.rpm
dir=/usr/share/csd/settings.d
dst=/lib/firmware/qcom/vpu
src=/var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn
[ "$(readlink -f "$src")" = "$src" ]
[ "$(stat -c '%u:%a' "$src")" = 0:644 ]
[ "$(findmnt -n -o TARGET --target "$src")" = / ]
[ "$(stat -Lc '%d:%i' /vendor/firmware/vpu20_4v.mbn)" = "$(stat -Lc '%d:%i' "$src")" ]
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  $src" |sha256sum -c -
rpm -K --nosignature "$hw" "$fw"
rpm -Uvh --test "$hw" "$fw"
for f in $(rpm -qpl "$hw" "$fw");do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 1;done
echo rpm_preflight=pass
mkdir tree
for f in "$hw" "$fw"; do rpm2cpio "$f" | (cd tree; "$bb" cpio -idm);done
cp -a "$dir/." "tree$dir/"
ssu-sysinfo -f |sort > before
ssu-sysinfo -k |sort > keys
ui=$(pidof lipstick)
pulse=$(pidof pulseaudio)
cat > check <<'END'
set -eu
mount --make-rprivate /
mount --bind "$PWD/tree/usr/share/csd/settings.d" /usr/share/csd/settings.d
mount -t tmpfs -o nosuid,nodev,noexec,size=1m tmpfs /lib/firmware/qcom
mkdir /lib/firmware/qcom/vpu
mount --bind "$PWD/tree/lib/firmware/qcom/vpu" /lib/firmware/qcom/vpu
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  /lib/firmware/qcom/vpu/vpu20_4v.mbn" |sha256sum -c -
ssu-sysinfo -f|sort > trial
ssu-sysinfo -k|sort|cmp - keys
for feature in BackCamera FrontCamera BackCameraFlashlight DisplayBacklight Bluetooth CellularData Display NFC SIMCardSlot TouchScreen Vibrator WLAN AccelerationSensor GyroSensor CompassSensor ProximitySensor;do
 grep -Fxq "Feature_$feature" trial
done
while read -r feature;do grep -Fxq "$feature" trial;done < before
[ "$(wc -l < trial)" = "$(($(wc -l < before)+16))" ]
cat trial
END
"$bb" timeout -k 2 15 unshare -m /bin/sh "$w/check"
ssu-sysinfo -f |sort|cmp - before
[ ! -e "$dst" ] && [ "$ui" = "$(pidof lipstick)" ] && [ "$pulse" = "$(pidof pulseaudio)" ] &&
 [ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ] || exit 1
echo "isolated_verification=pass|before=$(wc -l < before)|trial=$(wc -l < trial)|production_unchanged=1"
