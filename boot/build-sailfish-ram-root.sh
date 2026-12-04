#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
sdk=$(realpath "$1")
output=$(realpath -m "$2")
mode=${3:-native-devtmpfs}
[[ "$mode" == native-devtmpfs || "$mode" == stock-gki || "$mode" == marble-ram ]]
root=$output/rootfs
loader=/lib/ld-linux-aarch64.so.1
systemd=/usr/lib/systemd/systemd
grep -Fx 'ID=sailfishos' "$sdk/etc/sailfish-release"
mkdir -- "$output"
mkdir -p "$root"/{dev,proc,sys,run,etc/systemd/system,usr/lib/systemd,bin}

for executable in /bin/sh "$systemd"; do
    chroot "$sdk" "$loader" --list "$executable" |
        awk '$2 == "=>" && $3 ~ /^\// {print $3} $1 ~ /^\// {print $1}'
done > "$output/runtime-libraries.list"

while IFS= read -r path; do
    install -D -m "$(stat -Lc %a "$sdk$path")" "$sdk$path" "$root$path"
done < <(printf '%s\n' "$loader" "$systemd" /bin/sh /etc/sailfish-release /etc/os-release;
         LC_ALL=C sort -u "$output/runtime-libraries.list")

if [[ "$mode" != native-devtmpfs ]]; then
    install -m 0755 /bin/busybox "$root/bin/busybox"
    cat > "$root/init" <<'INIT'
#!/bin/busybox sh
set -e
bb() { /bin/busybox "$@"; }
bb mount -t proc proc /proc
bb mount -t sysfs sysfs /sys
bb mount -t tmpfs -o mode=0755,size=10m tmpfs /dev
bb mknod -m 600 /dev/console c 5 1
bb mknod -m 600 /dev/kmsg c 1 11
bb mknod -m 666 /dev/null c 1 3
bb mknod -m 666 /dev/zero c 1 5
bb mknod -m 666 /dev/random c 1 8
bb mknod -m 666 /dev/urandom c 1 9
bb mknod -m 666 /dev/tty c 5 0
bb mknod -m 666 /dev/ptmx c 5 2
bb mkdir -p /dev/pts /dev/shm
if [ -x /bin/ramdisk-pmsg ]; then
    if [ -r /sys/class/misc/pmsg0/dev ]; then
        IFS=: read -r major minor < /sys/class/misc/pmsg0/dev
        bb mknod -m 600 /dev/pmsg0 c "$major" "$minor"
    fi
    IFS= read -r run_id < /probe-id
    IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
    /bin/ramdisk-pmsg "marble-sailfish|phase=init|id=$run_id|boot_id=$boot_id" || :
    (bb sleep 85; /bin/ramdisk-pmsg "marble-sailfish|phase=watchdog-reboot|id=$run_id|boot_id=$boot_id" || :; bb reboot -nf) &
fi
printf '<5>%s\n' 'sailfish_early_dev=tmpfs' >/dev/kmsg || :
exec /usr/lib/systemd/systemd
INIT
    chmod 0755 "$root/init"
else
    ln -s "$systemd" "$root/init"
fi
if [[ "$mode" == marble-ram ]]; then
    id=${4:?a unique probe ID is required}
    [[ "$id" =~ ^[0-9a-f]{16}$ ]]
    printf '%s\n' "$id" > "$root/probe-id"
    cc -O2 -Wall -Wextra -Werror -static -s "$platform/ramdisk-pmsg.c" -o "$root/bin/ramdisk-pmsg"
    file "$root/bin/ramdisk-pmsg" | grep -E 'ARM aarch64.*statically linked'
fi
: > "$root/etc/machine-id"
cat > "$root/etc/systemd/system/marble-smoke.target" <<'UNIT'
[Unit]
Description=Sailfish port userspace smoke target
DefaultDependencies=no
Requires=marble-smoke.service
After=marble-smoke.service
UNIT
ln -s marble-smoke.target "$root/etc/systemd/system/default.target"
cat > "$root/etc/systemd/system/marble-smoke.service" <<'UNIT'
[Unit]
Description=Verify the Sailfish shell and systemd PID 1
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/bin/verify-sailfish
StandardInput=null
StandardOutput=null
StandardError=inherit
UNIT
cat > "$root/bin/verify-sailfish" <<'SCRIPT'
#!/bin/sh
set -eu
. /etc/sailfish-release
IFS= read -r init < /proc/1/comm
[ "$ID" = sailfishos ]
[ "$init" = systemd ]
printf '<5>sailfish_early_userspace=ready|release=%s|pid1=%s\n' "$VERSION_ID" "$init" >/dev/kmsg
if [ -x /bin/ramdisk-pmsg ]; then
    IFS= read -r run_id < /probe-id
    IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
    /bin/ramdisk-pmsg "marble-sailfish|phase=ready|id=$run_id|boot_id=$boot_id|release=$VERSION_ID|pid1=$init" || :
fi
SCRIPT
chmod 0755 "$root/bin/verify-sailfish"
chmod 0644 "$root/etc/systemd/system/marble-smoke.target" "$root/etc/systemd/system/marble-smoke.service"
(
    cd "$root"
    find . -print0 | LC_ALL=C sort -z | cpio --null -o --format newc --owner 0:0 --quiet |
        gzip -9 > "$output/sailfish-early-userspace.cpio.gz"
)
sha256sum "$output/sailfish-early-userspace.cpio.gz"
