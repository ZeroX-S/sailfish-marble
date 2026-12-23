#!/bin/sh
# Replace or verify the radio RPM in a writable Halium sidecar.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sidecar_radio_upgrade=blocked|reason=%s\n' "$1" >&2
    exit 1
}

if [ "$#" != 5 ]; then
    printf 'Usage: %s {--install|--check} RUN_ID BOOT_ID RPM SHA256\n' "$0" >&2
    exit 2
fi
mode=$1
case "$mode" in --install|--check) ;; *) fail mode ;; esac
run=$2
boot=$3
package=$4
sha=$5
name=adaptation-marble-halium-physical-radio
expected=$name-0.1-2.aarch64
assets=/usr/share/marble-halium/physical-radio
network=/marble-net
case "$sha" in ''|*[!a-f0-9]*) fail package-digest ;; esac
[ "${#sha}" = 64 ] || fail package-digest

[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-halium-dedicated-kernel ] &&
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity
read -r current profile board < "$network/mainline-identity" || fail boot-identity
[ "$current" = "$run" ] || fail boot-identity
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) fail boot-profile ;; esac
read -r uuid < "$network/sidecar-root" || fail sidecar-identity
[ ! -e "$network/sidecar-storage" ] && grep -Fxq \
    "marble_halium_phone_stage=reading-storage|id=$run|boot_id=$boot|source=sidecar|uuid=$uuid|root=ext4" \
    "$network/www/stage.log" || fail writable-sidecar
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in /dev/loop[0-9]*' ext4') ;; *) fail writable-sidecar ;; esac
for path in /usr /var/lib; do
    [ "$(readlink -f "$path")" = "$path" ] &&
        [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$path")" = "$root" ] || fail root-path
done
case "$package" in /run/*) ;; *) fail package-path ;; esac
[ -f "$package" ] && [ "$(readlink -f "$package")" = "$package" ] &&
    [ "$(findmnt -nr -o FSTYPE --target "$package")" = tmpfs ] || fail package-path
printf '%s  %s\n' "$sha" "$package" | sha256sum -c - || fail package-digest
nevra='%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n'
[ "$(rpm -qp --qf "$nevra" -- "$package")" = "$expected" ] || fail package-identity

work=$(mktemp -d /run/marble-radio-upgrade.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
rpm2cpio "$package" > "$work/payload.cpio" || fail package-extract
(
    cd "$work"
    "$network/.watchdog/busybox" cpio -id -F payload.cpio \
        ".$assets/typec-modules.sha256" ".$assets/wlan-modules.sha256"
) || fail package-extract
for component in typec wlan; do
    manifest=$work$assets/$component-modules.sha256
    [ -s "$manifest" ] && sha256sum -c "$manifest" >/dev/null || fail "$component-kernel-modules"
done

exec 9>/run/marble-sidecar-core-install.lock
flock -n 9 || fail installation-in-progress
file_digests='[%{FILENAMES}\t%{FILEDIGESTS}\n]'
rpm -qp --qf "$file_digests" -- "$package" > "$work/expected-files" || fail package-files

installed_matches()
{
    [ "$(rpm -q --qf "$nevra" "$name" 2>/dev/null)" = "$expected" ] &&
        rpm -q --qf "$file_digests" "$name" > "$work/installed-files" &&
        cmp -s "$work/expected-files" "$work/installed-files" &&
        rpm -V "$name" &&
        (cd "$assets" && sha256sum -c SHA256SUMS >/dev/null)
}

action=unchanged
if ! installed_matches; then
    [ "$mode" = --install ] || fail installed-content
    for unit in marble-halium-physical-radio@typec.service marble-halium-physical-radio@wlan.service \
        marble-halium-wlan-station.service; do
        state=$(systemctl show -p ActiveState --value "$unit") || fail service-state
        case "$state" in failed|inactive) ;; *) fail radio-in-use ;; esac
    done
    rpm -U --replacepkgs --test -- "$package" || fail rpm-preflight
    rpm -U --replacepkgs -- "$package" || fail rpm-install
    installed_matches || fail rpm-verify
    action=replaced
fi
if [ "$mode" = --install ]; then
    systemctl daemon-reload || fail daemon-reload
fi
printf 'marble_sidecar_radio_upgrade=ready|mode=%s|run=%s|boot_id=%s|package=%s|action=%s|kernel_modules=matched\n' \
    "$mode" "$run" "$boot" "$expected" "$action"
