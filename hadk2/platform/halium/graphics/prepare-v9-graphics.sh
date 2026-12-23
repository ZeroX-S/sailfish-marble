#!/bin/sh
# Give only the graphics nodes needed by Android to an existing RAM LXC profile.
set -eu

stage=/run/marble-halium
assets=/usr/share/marble-halium/graphics
config=${1:?generated android.conf required}
devices=$stage/graphics-dev
entries=$stage/graphics-device-entries
busybox=/marble-net/.watchdog/busybox

fail()
{
    printf 'marble_halium_graphics_devices=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ -f /run/marble-halium-enable ] && [ -f /run/marble-halium-dedicated-kernel ] &&
    [ -f "$stage/mounted" ] || fail not-a-dedicated-ram-boot
[ "$config" = "$stage/android.conf" ] && [ -f "$config" ] || fail missing-runtime-lxc-config
release=$(uname -r)
[ "$release" = "$(cat "$assets/kernel-release")" ] || fail v9-kernel-release-mismatch
[ ! -e "$entries" ] && [ ! -e "$devices" ] || fail graphics-already-prepared
sha256sum -c "$assets/hardware.sha256" > "$stage/graphics-hardware-digests.log" 2>&1 ||
    fail missing-or-mismatched-v9-graphics-assets

load_module()
{
    if command -v insmod >/dev/null 2>&1; then
        insmod "$@"
    else
        [ -x "$busybox" ] || fail missing-module-loader
        "$busybox" insmod "$@"
    fi
}

read_panel_parameters()
{
    boot_panel=
    boot_oled_wp=
    boot_debugpolicy=
    # insmod does not inherit module options from the kernel command line.
    # Treat its words as data and forward only the options used on Marble.
    set -f
    for argument in $1; do
        case "$argument" in
            msm_drm.dsi_display0=*)
                [ -z "$boot_panel" ] || fail duplicate-bootloader-dsi-panel
                boot_panel=${argument#*=}
                case "$boot_panel" in
                    qcom,mdss_dsi_?*:)
                        case "${boot_panel%:}" in *[!A-Za-z0-9_,]*) fail invalid-bootloader-dsi-panel ;; esac ;;
                    *) fail invalid-bootloader-dsi-panel ;;
                esac ;;
            msm_drm.oled_wp=*)
                [ -z "$boot_oled_wp" ] || fail duplicate-bootloader-oled-wp
                boot_oled_wp=${argument#*=}
                case "$boot_oled_wp" in ''|*[!0-9A-Fa-f]*) fail invalid-bootloader-oled-wp ;; esac
                [ "${#boot_oled_wp}" -eq 16 ] || fail invalid-bootloader-oled-wp ;;
            msm_drm.debugpolicy=*)
                [ -z "$boot_debugpolicy" ] || fail duplicate-bootloader-debugpolicy
                boot_debugpolicy=${argument#*=}
                case "$boot_debugpolicy" in 0x*) ;; *) fail invalid-bootloader-debugpolicy ;; esac
                case "${boot_debugpolicy#0x}" in ''|*[!0-9A-Fa-f]*) fail invalid-bootloader-debugpolicy ;; esac ;;
        esac
    done
    set +f
    [ -n "$boot_panel" ] || fail missing-bootloader-dsi-panel
}

load_display_module()
{
    set -- "$1" "dsi_display0=$boot_panel"
    if [ -n "$boot_oled_wp" ]; then
        set -- "$@" "oled_wp=$boot_oled_wp"
    fi
    if [ -n "$boot_debugpolicy" ]; then
        set -- "$@" "debugpolicy=$boot_debugpolicy"
    fi
    load_module "$@"
}

check_bound_panel()
{
    [ -r /sys/module/msm_drm/parameters/dsi_display0 ] &&
        [ "$(cat /sys/module/msm_drm/parameters/dsi_display0)" = "$boot_panel" ] ||
        fail drm-module-has-different-panel-selection
}

read_panel_parameters "$(cat /proc/cmdline)"
if grep -q '^msm_drm ' /proc/modules; then
    check_bound_panel
fi

while IFS= read -r module; do
    filename=${module##*/}
    name=$(printf '%s' "${filename%.ko}" | tr '-' '_')
    if grep -q "^$name " /proc/modules; then
        continue
    fi
    path=/lib/modules/$release/$module
    if [ "$name" = msm_drm ]; then
        load_display_module "$path" || fail module-msm_drm
        check_bound_panel
    elif ! load_module "$path" && ! grep -q "^$name " /proc/modules; then
        fail "module-$name"
    fi
done < "$assets/modules.load"

primary=
attempt=0
while [ "$attempt" -lt 10 ]; do
    for connector in /sys/class/drm/card[0-9]*-DSI-*; do
        [ -r "$connector/status" ] && [ "$(cat "$connector/status")" = connected ] || continue
        # Qualcomm may label this mode, for example, 1080x2400x120vid.
        grep -Eq '^1080x2400(x[1-9][0-9]*(vid|cmd)?)?$' "$connector/modes" || continue
        panel=${connector##*/}
        primary=${panel%%-*}
        break 2
    done
    attempt=$((attempt + 1))
    sleep 1
done
[ -n "$primary" ] || fail missing-connected-1080x2400-dsi-panel
[ -r /sys/class/kgsl/kgsl-3d0/dev ] || fail missing-kgsl-device

# /run is nodev. A bind-mounted clone would inherit nodev from its source,
# so put only the character-device clones on their own device-enabled mount.
mkdir -m 0755 "$devices"
mount -t tmpfs -o mode=0755,size=4m,dev,nosuid,noexec tmpfs "$devices" ||
    fail graphics-device-tmpfs-mount
awk -v target="$devices" '
    $5 == target {
        flags = "," $6 ","
        for (i = 7; i < NF; i++)
            if ($i == "-") {
                valid = ($(i + 1) == "tmpfs" && flags ~ /,nosuid,/ &&
                         flags ~ /,noexec,/ && flags !~ /,nodev,/)
                break
            }
    }
    END { exit !valid }
' /proc/self/mountinfo || fail graphics-device-tmpfs-flags
mkdir "$devices/dri" "$devices/dma_heap"
cat > "$entries" <<'LXC'
lxc.mount.entry = tmpfs dev/dri tmpfs nosuid,mode=0755,create=dir 0 0
lxc.mount.entry = tmpfs dev/dma_heap tmpfs nosuid,mode=0755,create=dir 0 0
LXC

add_device()
{
    identity=$1
    path=$2
    mode=$3
    owner=$4
    IFS=: read -r major minor < "$identity" || fail "missing-device-id-$path"
    case "$major" in ''|*[!0-9]*) fail "invalid-device-major-$path" ;; esac
    case "$minor" in ''|*[!0-9]*) fail "invalid-device-minor-$path" ;; esac

    # Android init may chmod devices through its ueventd rules. A separate
    # inode lets it do that without changing the host's graphics permissions.
    mknod -m "$mode" "$devices/$path" c "$major" "$minor"
    chown "$owner" "$devices/$path"
    mkdir -p "$(dirname "/dev/$path")"
    if [ ! -e "/dev/$path" ]; then
        mknod -m 0600 "/dev/$path" c "$major" "$minor"
    fi
    [ -c "/dev/$path" ] &&
        [ "$(stat -L -c '%t:%T' "/dev/$path")" = "$(printf '%x:%x' "$major" "$minor")" ] ||
        fail "unexpected-host-$path"
    {
        printf 'lxc.cgroup.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.cgroup2.devices.allow = c %s:%s rw\n' "$major" "$minor"
        printf 'lxc.mount.entry = %s dev/%s none bind,create=file 0 0\n' "$devices/$path" "$path"
    } >> "$entries"
}

add_device "/sys/class/drm/$primary/dev" "dri/$primary" 0666 0:1003
primary_device=$(readlink -f "/sys/class/drm/$primary/device")
for link in /sys/class/drm/renderD*; do
    [ -r "$link/dev" ] && [ "$(readlink -f "$link/device")" = "$primary_device" ] || continue
    add_device "$link/dev" "dri/${link##*/}" 0666 0:1003
done
add_device /sys/class/kgsl/kgsl-3d0/dev kgsl-3d0 0666 1000:1000

# HWC2's synchronized command queues use ashmem on this API32 stack.
# Both the Android server and libhybris in the Sailfish session need it.
[ -r /sys/class/misc/ashmem/dev ] || fail missing-ashmem-device
add_device /sys/class/misc/ashmem/dev ashmem 0666 0:0
chmod 0666 /dev/ashmem || fail sailfish-ashmem-permission

heaps=0
for link in /sys/class/dma_heap/*; do
    [ -r "$link/dev" ] || continue
    heap=${link##*/}
    case "$heap" in
        system|system-uncached|system-secure|qcom,*)
            add_device "$link/dev" "dma_heap/$heap" 0444 1000:1000
            heaps=$((heaps + 1)) ;;
    esac
done
[ "$heaps" -gt 0 ] || fail missing-dma-heaps
if [ -r /sys/class/misc/ion/dev ]; then
    add_device /sys/class/misc/ion/dev ion 0664 1000:1000
fi

cat "$entries" >> "$config"
printf 'marble_halium_graphics_devices=ready|panel=%s|boot_panel=%s|dsi_mode=1080x2400|dma_heaps=%s|kgsl=yes\n' \
    "$panel" "${boot_panel%:}" "$heaps"
