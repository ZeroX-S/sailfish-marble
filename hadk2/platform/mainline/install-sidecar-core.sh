#!/bin/sh
# Install the matched Halium graphics, WLAN and USB packages in the private root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 022

fail()
{
    printf 'marble_sidecar_core_install=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 4 ] || { printf 'Usage: %s RUN_ID BOOT_ID PAYLOAD_DIRECTORY MANIFEST_SHA256\n' "$0" >&2; exit 2; }
run=$1
boot=$2
[ -d "$3" ] || fail payload-path
payload=$(readlink -f "$3") || fail payload-path
manifest_sha=$4
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-halium-dedicated-kernel ] &&
    [ -s /marble-net/sidecar-root ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] ||
    fail private-sidecar
read -r current profile board < /marble-net/mainline-identity || fail boot-profile
[ "$current" = "$run" ] || fail run-id
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) fail boot-profile ;; esac
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in /dev/loop[0-9]*' ext4') ;; *) fail private-sidecar ;; esac
for path in /etc /usr /var/lib; do
    [ "$(readlink -f "$path")" = "$path" ] &&
        [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$path")" = "$root" ] || fail root-path
done
[ "$(findmnt -nr -o FSTYPE --target "$payload")" = tmpfs ] || fail payload-mount
case "$manifest_sha" in ''|*[!a-f0-9]*) fail manifest-digest ;; esac
[ "${#manifest_sha}" = 64 ] || fail manifest-digest
(cd "$payload" && printf '%s  SHA256SUMS\n' "$manifest_sha" | sha256sum -c - && sha256sum -c SHA256SUMS) ||
    fail payload-integrity

exec 9>/run/marble-sidecar-core-install.lock
flock -n 9 || fail installation-in-progress
if systemctl is-active --quiet marble-halium-hwc2-prepare.service marble-halium-hwc2-session.service \
    marble-halium-wlan-uplink.service marble-usb-mtp-window.service usb-moded.service \
    marble-halium-physical-radio@typec.service marble-halium-physical-radio@wlan.service \
    marble-halium-wlan-station.service; then
    fail active-core-service
fi
for comm in /proc/[0-9]*/comm; do
    IFS= read -r name < "$comm" 2>/dev/null || continue
    [ "$name" != lipstick ] || fail visible-session-running
done

set -- "$payload"/rpm/*.rpm
format='%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n'
graphics=$(rpm -qp --qf "$format" "$payload"/rpm/adaptation-marble-halium-hwc2-session-*.rpm) ||
    fail graphics-package-identity
case "$graphics" in
    adaptation-marble-halium-hwc2-session-0.1-[3-9].aarch64|adaptation-marble-halium-hwc2-session-0.1-10.aarch64) ;;
    *) fail graphics-package-identity ;;
esac
mtp=$(rpm -qp --qf "$format" "$payload"/rpm/adaptation-marble-halium-mtp-*.rpm) || fail mtp-package-identity
case "$mtp" in
    adaptation-marble-halium-mtp-0.1-[3-7].noarch) ;;
    *) fail mtp-package-identity ;;
esac
expected="$graphics
$mtp"
radio=adaptation-marble-halium-physical-radio-0.1-2.aarch64
if [ -f "$payload/rpm/$radio.rpm" ]; then
    [ "$profile:$board" = physical:marble ] || fail physical-radio-profile
    expected="$expected
$radio"
fi
station=
for candidate in "$payload"/rpm/adaptation-marble-halium-wlan-station-*.aarch64.rpm; do
    [ -f "$candidate" ] || continue
    [ -z "$station" ] || fail duplicate-wlan-station
    station=$(rpm -qp --qf "$format" "$candidate") || fail wlan-station-identity
    case "$station" in
        adaptation-marble-halium-wlan-station-0.1-1.aarch64|adaptation-marble-halium-wlan-station-0.2-[12].aarch64) ;;
        *) fail wlan-station-identity ;;
    esac
    [ "$profile:$board" = physical:marble ] || fail wlan-station-profile
    expected="$expected
$station"
done
expected="$expected
adaptation-marble-halium-wlan-uplink-0.1-3.noarch
mtdev-1.1.6+git1-1.6.6.jolla.aarch64
qt5-plugin-generic-evdev-5.6.3+git61-1.20.1.jolla.aarch64"
packages=$(rpm -qp --qf "$format" "$@") || fail rpm-query
[ "$packages" = "$expected" ] || fail package-identity
rpm -U --replacepkgs --test "$@" || fail rpm-preflight

base=/var/lib/marble-halium
mkdir -p -- "$base"
[ "$(readlink -f "$base")" = "$base" ] &&
    [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$base")" = "$root" ] || fail assets-root
work=$(mktemp -d "$base/.core-install.XXXXXXXX")
mutated=no
complete=no
cleanup()
{
    if [ "$mutated" = no ] || [ "$complete" = yes ]; then
        rm -rf -- "$work"
    else
        printf 'marble_sidecar_core_recovery|directory=%s\n' "$work" >&2
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for component in hwc2 wlan; do
    parent=$base/$component
    mkdir -p -- "$parent"
    [ "$(readlink -f "$parent")" = "$parent" ] &&
        [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$parent")" = "$root" ] || fail assets-root
    existing=$parent/assets
    if [ -e "$existing" ] || [ -L "$existing" ]; then
        [ "$(readlink -f "$existing")" = "$existing" ] &&
            [ "$(findmnt -nr -o SOURCE,FSTYPE --target "$existing")" = "$root" ] || fail assets-root
        if (cd "$existing"; sha256sum -c "$payload/$component.sha256") >/dev/null 2>&1; then
            continue
        fi
        case "$component" in
            hwc2)
                prior_manifest=/usr/share/marble-halium/graphics/hwc2-hardware.sha256
                prior_package=adaptation-marble-halium-hwc2-session
                ;;
            wlan)
                prior_manifest=/usr/share/marble-halium/wlan-assets.sha256
                prior_package=adaptation-marble-halium-wlan-uplink
                ;;
        esac
        rpm -V "$prior_package" && (cd "$existing"; sha256sum -c "$prior_manifest") ||
            fail "existing-$component-assets"
    fi
    mkdir "$work/$component"
    tar --no-same-owner --no-same-permissions -xzf "$payload/$component.tar.gz" -C "$work/$component"
    (cd "$work/$component"; sha256sum -c "$payload/$component.sha256") || fail "$component-assets"
    chmod 0755 "$work/$component"
done

mutated=yes
rpm -U --replacepkgs "$@" || fail rpm-install
while IFS= read -r package; do
    rpm -q --quiet "$package" && rpm -V "$package" || fail rpm-verify
done <<PACKAGES
$expected
PACKAGES
cmp -s "$payload/hwc2.sha256" /usr/share/marble-halium/graphics/hwc2-hardware.sha256 &&
    cmp -s "$payload/wlan.sha256" /usr/share/marble-halium/wlan-assets.sha256 || fail installed-manifest
for component in hwc2 wlan; do
    if [ -d "$work/$component" ]; then
        if [ -d "$base/$component/assets" ]; then
            mv -T -- "$base/$component/assets" "$work/$component.prior"
        fi
        mv -T -- "$work/$component" "$base/$component/assets"
    fi
    (cd "$base/$component/assets"; sha256sum -c "$payload/$component.sha256") || fail "installed-$component-assets"
done
sync -f "$base"
complete=yes
graphics=${graphics#adaptation-marble-halium-hwc2-session-}
mtp=${mtp#adaptation-marble-halium-mtp-}
printf 'marble_sidecar_core_install=ready|run=%s|boot_id=%s|graphics=%s|wlan=0.1-3|mtp=%s|station=%s\n' \
    "$run" "$boot" "${graphics%.aarch64}" "${mtp%.noarch}" "${station:-none}"
