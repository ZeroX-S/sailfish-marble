#!/bin/sh
# Run the verified physical radio preparation from the installed sidecar.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sidecar_radio=blocked|reason=%s\n' "$1" >&2
    exit 1
}

component=${1:-}
case "$#:$component" in 1:typec|1:wlan) ;; *) fail component ;; esac
[ "$(id -u):$(uname -r)" = 0:7.2.8-marble-hadk2 ] && [ -f /run/marble-hardware ] &&
    [ -f /run/marble-hardware ] && [ -f /run/marble-hardware ] || fail sidecar-required
test -f /run/marble-hardware
run=$(tr -d "-" < /proc/sys/kernel/random/boot_id)
[ -f /run/marble-hardware ] || fail physical-marble-required
boot=$(cat /proc/sys/kernel/random/boot_id)
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
/usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv / root
lib=$(readlink -f /lib)
case "$lib" in /lib|/usr/lib) ;; *) fail firmware-path ;; esac
[ "$(findmnt -nr -o SOURCE,FSTYPE --target "$lib")" = "$root" ] &&
    [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail sidecar-paths

assets=/usr/share/marble-hadk2-dual/physical-radio
helpers=/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio
[ "$(findmnt -nr -o SOURCE,FSTYPE --target "$assets")" = "$root" ] || fail assets-root
(
    cd "$assets"
    sha256sum -c SHA256SUMS >/dev/null
    sha256sum -c "$component-modules.sha256" >/dev/null
) || fail asset-or-kernel-integrity

exec 9>/run/marble-sidecar-radio.lock
flock -w 75 9 || fail preparation-in-flight
[ ! -L "$lib/firmware" ] || fail firmware-link
mkdir -p -- "$lib/firmware"
stage=$(mktemp -d /run/marble-core.XXXXXX)
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' INT HUP TERM
tar -xzf "$assets/$component.tar.gz" -C "$stage" || fail unpack
case "$component" in
    typec) "$helpers/phone-core-typec.sh" --sidecar-boot "$boot" "$stage/adsp" "$stage/modules" ;;
    wlan) "$helpers/phone-core-wlan.sh" --prepare-sidecar "$boot" "$stage" ;;
esac
printf 'marble_sidecar_radio=ready|component=%s|run=%s|boot_id=%s\n' "$component" "$run" "$boot"
