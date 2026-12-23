#!/bin/sh
# Verify the service's next-start view without restarting it or opening any device.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
hal=/usr/libexec/marble-native-camera-hal
data=/usr/share/marble-halium/camera
conf=/usr/lib/systemd/system/marble-halium-camera.service.d/96-native-camera-hal.conf
[ "$(rpm -q adaptation-marble-native-camera-hal)" = adaptation-marble-native-camera-hal-0.1-15.aarch64 ]
rpm -V adaptation-marble-native-camera-hal adaptation-marble-halium-camera adaptation-marble-native-camera-focus
[ "$(grep -c '^BindReadOnlyPaths=$' "$conf")" = 1 ]
[ "$(grep -c '^BindReadOnlyPaths=/' "$conf")" = 9 ]
[ "$(sed -n '2p' "$conf")" = BindReadOnlyPaths= ]
[ "$(systemctl show marble-halium-camera.service -p FragmentPath --value)" = /etc/systemd/system/marble-halium-camera.service ]
grep -Fq 'cp -R /usr/share/marble-halium/camera/. ./' /usr/libexec/marble-official/marble-halium-camera/start
[ "$(cat /sys/fs/ext4/dm-0/errors_count)" = 0 ]
echo boot=$(cat /proc/sys/kernel/random/boot_id)
umask 077
work=$(mktemp -d /run/marble-next-start.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
sed -n 's@^BindReadOnlyPaths=\(/usr/libexec/marble-native-camera-hal/[^:]*\):/usr/share/marble-halium/camera/\(.*\)$@\2 \1@p' "$conf" > "$work/overlay"
[ "$(wc -l < "$work/overlay")" -eq 9 ]
[ "$(cut -d' ' -f1 "$work/overlay" |sort -u|wc -l)" -eq 9 ]
grep -Fxq "SHA256SUMS $hal/SHA256SUMS" "$work/overlay"
(cd "$data"; /usr/libexec/marble-official/busybox sha256sum -s -c SHA256SUMS)
count=0; replaced=0
while read -r hash file; do
    case "$file" in ./*) rel=${file#./} ;; *) exit 1;; esac
    case "$rel" in *..*|/*|*' '*) exit 1;; esac
    path=$(awk -v n="$rel" '$1==n {print $2}' "$work/overlay")
    if [ -n "$path" ]; then
        replaced=$((replaced+1))
    else path=$data/$rel;fi
    [ -f "$path" ] && [ "$(readlink -f "$path")" = "$path" ] || exit 1
    printf '%s  %s\n' "$hash" "$path" >> "$work/check"
    count=$((count+1))
done < "$hal/SHA256SUMS"
[ "$replaced" -eq 8 ]
[ "$count" = "$(wc -l < "$data/SHA256SUMS")" ]
/usr/libexec/marble-official/busybox sha256sum -s -c "$work/check"
printf 'camera_next_start=pass|manifest_entries=%s|payload_overrides=%s|service_restarts=0|capture=0\n' "$count" "$replaced"
sha256sum "$hal/runtime/lib64/libcamera.so"
