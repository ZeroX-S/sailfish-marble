#!/bin/sh
set -eu
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
fail() { echo "modem v2: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=yes ;;
        --root) shift; [ "$#" -gt 0 ] || fail "missing root directory"; root=$1 ;;
        *) fail "usage: install-modem-gnss-v2.sh [--dry-run] [--root /mounted/root]" ;;
    esac
    shift
done
root=$(CDPATH='' cd -P "$root" && pwd)
prefix=${root%/}
release=5.10.245-gki-g992742f9cdcc
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)
grep -Fxq ID=sailfishos "$prefix/etc/sailfish-release"
grep -Eq '^VERSION_ID="?5\.3\.0\.22"?$' "$prefix/etc/sailfish-release"
[ "$root" != / ] || [ "$(uname -r)" = "$release" ] || fail "unexpected running kernel"
(cd "$root" && sha256sum -c "$pack/V1-KMOD-SHA256SUMS" >/dev/null)
chroot "$root" /usr/bin/rpm -q geoclue-provider-hybris-binder libgbinder-radio libgbinder-tools \
    libgrilio libgrilio-binder ofono-ril-binder-plugin ofono-ril-plugin telepathy-ring >/dev/null ||
    fail 'v1 telephony and GNSS RPMs are required'
[ -x "$prefix/usr/libexec/marble-hal/hal-helper" ] || fail 'Wave 3A hal-helper is required'
[ -x "$prefix/usr/libexec/marble-modem/enter-shadow" ] || fail 'v1 RMTFS jail is required'

dir=usr/libexec/marble-modem
units=usr/lib/systemd/system
files="$dir/modem-control $dir/run-shadow $dir/hal-state $dir/run-hal $dir/enter-android \
$dir/radio-properties $dir/hwservicemanager $dir/servicemanager $dir/gbinder.conf \
$dir/hidl-services $dir/aidl-services $dir/ipa-firmware.sha256 $units/marble-radio-hal.service \
$units/marble-mss.service $units/marble-geoclue-trial@.service"
for path in $files; do
    src=$pack/payload/$path
    dst=$prefix/$path
    [ -f "$src" ] && [ ! -L "$src" ] || fail "missing regular payload file $path"
    grep -Eq "^[[:xdigit:]]{64}  payload/$path\$" "$pack/SHA256SUMS" ||
        fail "missing checksum for $path"
    parent=$(CDPATH='' cd -P "${dst%/*}" && pwd)
    case "$parent/" in "$prefix/"*) ;; *) fail "directory escapes target root";; esac
    [ ! -L "$dst" ] || fail "$path is a symbolic link"
    [ ! -e "$dst" ] || [ -f "$dst" ] || fail "$path is not a regular file"
done
if [ "$dry" = yes ]; then
    echo 'modem-gnss-v2 dry run passed'
    exit 0
fi

[ "$(id -u)" = 0 ] || fail "root is required for installation"
if [ "$root" = / ]; then
    for unit in marble-mss marble-rmtfs-shadow marble-radio-hal marble-radio-properties marble-radio-state; do
        if systemctl is-active --quiet "$unit.service"; then
            fail "stop $unit.service before updating"
        fi
    done
fi

temp=
trap '[ -z "$temp" ] || rm -f "$temp"' EXIT
trap 'exit 1' HUP INT TERM
for path in $files; do
    dst=$prefix/$path
    src=$pack/payload/$path
    case "$path" in
        *.service|*.conf|*-services|*.sha256) mode=0644 ;;
        *) mode=0755 ;;
    esac
    temp=$(mktemp "${dst%/*}/.marble-p3.XXXXXX")
    install -m "$mode" "$src" "$temp"
    mv -f "$temp" "$dst"
    temp=
done
if [ "$root" = / ]; then systemctl daemon-reload; fi
echo 'modem-gnss-v2 staged. Activation is manual.'
