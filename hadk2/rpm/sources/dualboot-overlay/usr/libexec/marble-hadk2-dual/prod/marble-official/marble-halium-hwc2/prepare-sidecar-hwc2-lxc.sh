#!/bin/sh
# Supply the verified Marble HWC2 assets to the next Android container start.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

stage=/run/marble-hwc2-prepare
config=/usr/share/marble-halium/android.conf
assets=/usr/share/marble-hadk2-dual/hwc2
manifest=/usr/share/marble-hadk2-dual/hwc2.sha256
bb=/usr/libexec/marble-official/busybox
boot=$(cat /proc/sys/kernel/random/boot_id)

fail()
{
    printf 'marble_hwc2_prepare=blocked|reason=%s\n' "$1" >&2
    printf '<3>marble_hwc2_prepare=blocked|reason=%s\n' "$1" 2>/dev/null > /dev/kmsg || :
    exit 1
}

release()
{
    [ -d "$stage" ] || return 0
    [ -f "$stage/boot-id" ] && [ "$(cat "$stage/boot-id")" = "$boot" ] ||
        fail unowned-runtime-directory
    if [ -f "$stage/android.conf" ] &&
        [ "$(stat -c '%d:%i' "$config")" = "$(stat -c '%d:%i' "$stage/android.conf")" ]; then
        umount "$config" || fail restore-lxc-config
    elif [ -e "$stage/config-bound" ]; then
        fail changed-lxc-config-binding
    fi
    if mountpoint -q "$stage/dev"; then umount "$stage/dev" || fail release-graphics-devices; fi
    rm -rf -- "$stage"
}

case "${1:-start}" in
    stop) release; exit ;;
    start) ;;
    *) exit 2 ;;
esac
[ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ] && [ -f /run/marble-hardware ] ||
    fail sidecar-root-required
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root || fail wrong-root-lv
run=$(tr -d "-" < /proc/sys/kernel/random/boot_id)
[ "$(uname -r)" = 7.2.8-marble-hadk2 ] || fail marble-kernel-required
# mount-android is a required, ordered oneshot. A missing marker after it
# exits successfully violates its publication contract.
[ -f /run/marble-halium/mounted ] || fail android-mount-marker
[ "$("$bb" timeout -k 1 4 lxc-info -n android -sH)" = STOPPED ] ||
    fail android-container-state

msm_attempt=0
until [ -r /sys/module/msm/parameters/marble_sde_compat ]; do
    [ "$msm_attempt" -lt 32 ] || fail msm-module-not-ready
    msm_attempt=$((msm_attempt + 1))
    sleep 0.25
done
[ "$(cat /sys/module/msm/parameters/marble_sde_compat)" = Y ] ||
    fail sde-kernel-contract
[ -f "$config" ] && [ ! -L "$config" ] || fail lxc-config
[ -d "$assets" ] && [ "$(readlink -f "$assets")" = "$assets" ] || fail assets-directory
printf '%s  %s\n' 79c8ae0e19b884743f66d027500cff07a4bdd5e21ff3cd7176e08492fd1c4c57 \
    /vendor/lib64/libsdedrm.so | sha256sum -c - || fail stock-sde-library

mkdir -m 0700 "$stage" || fail occupied-runtime-directory
if ! printf '%s\n' "$boot" > "$stage/boot-id"; then
    rm -f -- "$stage/boot-id"
    rmdir "$stage"
    fail runtime-ownership
fi
cleanup()
{
    rc=$?
    trap - EXIT
    if [ "$rc" != 0 ]; then release; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

while read -r _ path; do
    [ -f "$assets/$path" ] && [ "$(readlink -f "$assets/$path")" = "$assets/$path" ] ||
        fail missing-or-linked-asset
    install -D -m 0644 "$assets/$path" "$stage/$path"
done < "$manifest"
(cd "$stage"; sha256sum -c "$manifest") || fail hardware-assets-integrity
sh /usr/libexec/marble-hadk2-dual/prod/marble-halium-hwc2/prepare-marble-sde-atomic-sync.sh \
    /vendor/lib64/libdrm.so "$stage/libdrm.so" || fail atomic-commit-compatibility
sed -n 's@  gpu/@  @p' "$manifest" > "$stage/gpu/SHA256SUMS"
chmod 0755 "$stage/gpu/probe-device"
sh /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2/probe-phone-kgsl.sh "$run" "$boot" "$stage/gpu" || fail kgsl-prepare
if [ ! -d /sys/module/evdev ]; then
    "$bb" timeout -k 2 10 "$bb" insmod "$stage/evdev.ko" ||
        [ -d /sys/module/evdev ] || fail evdev-module
fi

card=
dsi_attempt=0
while [ -z "$card" ] && [ "$dsi_attempt" -lt 80 ]; do
    for connector in /sys/class/drm/card*-DSI-*; do
        [ -r "$connector/status" ] && [ "$(cat "$connector/status")" = connected ] ||
            continue
        grep -Fxq 1080x2400 "$connector/modes" || continue
        name=${connector##*/}
        candidate=${name%%-*}
        [ -r "/sys/class/drm/$candidate/dev" ] && [ -c "/dev/dri/$candidate" ] || continue
        [ -z "$card" ] || fail multiple-panels
        card=$candidate
    done
    [ -n "$card" ] && break
    dsi_attempt=$((dsi_attempt + 1))
    sleep 0.25
done
[ -n "$card" ] || fail no-dsi-panel

panel=/proc/device-tree/soc@0/display-subsystem@ae00000/dsi@ae94000/panel@0/compatible
lamp=/sys/class/backlight/ae94000.dsi.0
if [ -r "$panel" ] && [ -r "$lamp/brightness" ] &&
    [ "$(tr -d '\000' < "$panel")" = xiaomi,marble-m16t-36-0d-0b ]; then
    {
        requested=$(cat "$lamp/brightness")
        actual=$(cat "$lamp/actual_brightness" 2>/dev/null || :)
        printf 'marble_hwc2_panel_start=initial|boot_id=%s|requested=%s|readback=%s\n' \
            "$boot" "$requested" "${actual:-unavailable}"
        if [ "$actual" != "$requested" ]; then
            if "$bb" timeout -k 2 12 /usr/libexec/marble-halium-hwc2/probe-native-drm \
                --cycle-dsi "/dev/dri/$card"; then
                for _ in 1 2 3 4 5 6 7 8; do
                    actual=$(cat "$lamp/actual_brightness" 2>/dev/null || :)
                    [ "$actual" != "$requested" ] || break
                    sleep 0.25
                done
            fi
        fi
        if [ "$actual" = "$requested" ]; then
            printf 'marble_hwc2_panel_start=ready|boot_id=%s|readback=%s\n' "$boot" "$actual"
        else
            printf 'marble_hwc2_panel_start=pending|boot_id=%s|reason=dcs-readback\n' "$boot"
        fi
    } > "$stage/panel-start.log" 2>&1
    cat "$stage/panel-start.log"
fi

mkdir "$stage/dev"
mount -t tmpfs -o mode=0755,size=128k,dev,nosuid,noexec tmpfs "$stage/dev" ||
    fail device-mount
case ",$(findmnt -nr -o OPTIONS --mountpoint "$stage/dev")," in
    *,nodev,*) fail device-mount-flags ;;
esac
cp -- "$config" "$stage/android.conf"
cat >> "$stage/android.conf" <<'LXC'
lxc.mount.entry = tmpfs dev/dri tmpfs nosuid,mode=0755,create=dir 0 0
lxc.mount.entry = tmpfs dev/dma_heap tmpfs nosuid,mode=0755,create=dir 0 0
LXC

expose()
{
    IFS=: read -r major minor < "$1" || fail hardware-device-number
    case "$major:$minor" in :*|*:|*[!0-9:]*) fail hardware-device-number ;; esac
    name=${2##*/}
    "$bb" mknod -m 0666 "$stage/dev/$name" c "$major" "$minor"
    {
        printf 'lxc.cgroup.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.cgroup2.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.mount.entry = %s dev/%s none bind,create=file 0 0\n' "$stage/dev/$name" "$2"
    } >> "$stage/android.conf"
}

heap_attempt=0
while [ ! -r /sys/class/dma_heap/system/dev ] && [ "$heap_attempt" -lt 60 ]; do
    heap_attempt=$((heap_attempt + 1))
    sleep 0.25
done
[ -r /sys/class/dma_heap/system/dev ] || fail system-dma-heap-not-ready
expose "/sys/class/drm/$card/dev" "dri/$card"
if [ "$card" != card0 ]; then expose "/sys/class/drm/$card/dev" dri/card0; fi
expose /sys/class/dma_heap/system/dev dma_heap/qcom,system
expose /sys/class/kgsl/kgsl-3d0/dev kgsl-3d0
printf 'lxc.mount.entry = %s vendor/lib64/libsdedrm.so none bind,ro 0 0\n' \
    "$stage/libsdedrm.so" >> "$stage/android.conf"
printf 'lxc.mount.entry = %s vendor/lib64/libdrm.so none bind,ro 0 0\n' \
    "$stage/libdrm.so" >> "$stage/android.conf"
chmod 0644 "$stage/android.conf"
mount --bind "$stage/android.conf" "$config" || fail lxc-config-bind
touch "$stage/config-bound"
printf 'marble_hwc2_prepare=ready|boot_id=%s|panel=%s|heap=qcom,system|dsi_wait=%s|heap_wait=%s\n' "$boot" "$card" "$dsi_attempt" "$heap_attempt"
printf '<6>marble_hwc2_prepare=ready|boot_id=%s|panel=%s|heap=qcom,system|dsi_wait=%s|heap_wait=%s\n' "$boot" "$card" "$dsi_attempt" "$heap_attempt" 2>/dev/null > /dev/kmsg || :
