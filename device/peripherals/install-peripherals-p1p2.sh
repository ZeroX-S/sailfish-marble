#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022
die() { echo "$*" >&2; exit 1; }
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
audio=no
while [ "$#" -gt 0 ]; do
    case "$1" in
        --root) [ "$#" -ge 2 ] || die 'Missing root path'; root=$2; shift 2 ;;
        --dry-run) dry=yes; shift ;;
        --enable-audio) audio=yes; shift ;;
        *) die "Usage: $0 [--root DIRECTORY] [--dry-run] [--enable-audio]" ;;
    esac
done
root=$(CDPATH='' cd -P "$root" && pwd)
prefix=${root%/}
release=5.10.245-gki-g992742f9cdcc
cd "$pack"
sha256sum -c SHA256SUMS >/dev/null || die 'Peripheral pack checksum failed'
grep -qx 'ID=sailfishos' "$prefix/etc/sailfish-release" &&
    grep -qx 'VERSION_ID=5.3.0.22' "$prefix/etc/sailfish-release" || die 'Expected Sailfish OS 5.3.0.22'
if [ "$root" = / ]; then [ "$(uname -r)" = "$release" ] || die 'Running kernel differs'; fi
(cd "$root" && sha256sum -c "$pack/BASE-SHA256SUMS" >/dev/null) || die 'Standard base modules or ADSP firmware differ'
/sbin/depmod --version | grep -q '^kmod version ' || die 'kmod /sbin/depmod required'
safe_parent() {
    parent=${1%/*}
    while [ ! -d "$parent" ]; do
        [ ! -L "$parent" ] || die "Dangling parent: $parent"
        parent=${parent%/*}
        [ -n "$parent" ] || parent=/
    done
    resolved=$(CDPATH='' cd -P "$parent" && pwd)
    case "$resolved/" in "$prefix/"*) ;; *) die "Outside target root: $resolved" ;; esac
}
check_file() {
    safe_parent "$1"
    [ ! -L "$1" ] || die "Conflicting symlink: $1"
    [ -e "$1" ] || return 0
    [ -f "$1" ] || die "Conflicting path: $1"
    cmp -s "$1" "$2" && return 0
    # Accept the installed bytes from the original v1 cold-boot release.
    # The active audio drop-in and the staged template share the same source.
    case "$2" in
        payload/etc/modprobe.d/95-marble-peripherals.conf) old=694c4d67c19818a09aaaf678366f2dbf33aa7596c4b4732e638b12778a9f139a ;;
        payload/lib/modules/"$release"/extra/marble/machine_dlkm.ko) old=b15dd84bfe3e7c46196bc6fd399286bc109861f55fbc55bf834fd39b294af80c ;;
        payload/lib/modules/"$release"/extra/marble/audio_pkt_dlkm.ko) old=1daca3b31dfaf1d590cd037f0f58356a541ceb89fb819cc3c06152a6157cbb88 ;;
        payload/usr/libexec/marble/start-slpi) old=6695df4bb221c635b856ef4f80f5b0c131d5fbcff98f144a08889df8c92d642a ;;
        payload/usr/share/marble-peripherals/96-ukee.conf) old=085c36eb353b35c6c042025fb100fdb6fd77c6f00ff797b715757aee65d8a432 ;;
        *) die "Existing file differs: $1" ;;
    esac
    current=$(sha256sum < "$1")
    [ "${current%% *}" = "$old" ] || die "Existing file differs: $1"
}
# Preflight all paths before installing anything. Never copy unlisted files.
while read -r sum file; do
    case "$file" in payload/*) check_file "$prefix/${file#payload/}" "$file" ;; esac
done < SHA256SUMS
board_links() {
    "$1" "$prefix/etc/acdbdata/ukee_mtp" ../../lib/firmware/acdbdata/ukee_mtp
    "$1" "$prefix/var/lib/nemo-pulseaudio-parameters/modes/ihf/mainvolume" ../../algs/mainvolume/ihf
}
check_link() {
    safe_parent "$1"
    if [ -L "$1" ]; then
        [ "$(readlink "$1")" = "$2" ] || die "Different symlink: $1"
    elif [ -e "$1" ]; then die "Conflicting path: $1"; fi
}
board_links check_link
bootconf=$prefix/etc/systemd/system/marble-hw-prep.service.d/96-ukee.conf
if [ "$audio" = yes ]; then check_file "$bootconf" payload/usr/share/marble-peripherals/96-ukee.conf; fi
target() {
    if [ "$root" = / ]; then "$@"; else chroot "$root" "$@"; fi
}
if [ "$dry" = yes ]; then
    echo "Verified pack and base; dry run for $root completed"
    exit 0
fi
[ "$(id -u)" = 0 ] || die 'Root required for installation'
lock=$prefix/etc/.marble-peripherals-install
mkdir "$lock" || die "Install lock exists: $lock"
temp=
cleanup() { [ -z "$temp" ] || rm -f "$temp"; rmdir "$lock"; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
copy_file() {
    src=$1
    dest=$2
    if [ -x "$src" ]; then mode=755; else mode=644; fi
    if [ -f "$dest" ] && cmp -s "$src" "$dest" && [ "$(stat -c %a:%u:%g "$dest")" = "$mode:0:0" ]; then
        return 0
    fi
    mkdir -p "${dest%/*}"
    temp=$(mktemp "${dest%/*}/.marble-peripherals.XXXXXX")
    cp "$src" "$temp"
    chmod "$mode" "$temp"
    mv -f "$temp" "$dest"
    temp=
}
if ! target getent group nfc >/dev/null; then target /usr/sbin/groupadd -r nfc; fi
if ! target getent passwd nfc >/dev/null; then
    target /usr/sbin/useradd -r -g nfc -M -d /var/lib/nfcd -s /sbin/nologin nfc
fi
[ "$(target id -gn nfc)" = nfc ] || die 'Existing NFC account has a different primary group'
while read -r sum file; do
    case "$file" in payload/*) copy_file "$file" "$prefix/${file#payload/}" ;; esac
done < SHA256SUMS
add_link() {
    mkdir -p "${1%/*}"
    [ -L "$1" ] || ln -s "$2" "$1"
}
board_links add_link
if [ "$audio" = yes ]; then copy_file payload/usr/share/marble-peripherals/96-ukee.conf "$bootconf"; fi
mkdir -p "$prefix/var/lib/nfcd"
target chown nfc:nfc /var/lib/nfcd
chmod 0700 "$prefix/var/lib/nfcd"
if [ "$root" = / ]; then
    /sbin/depmod -a "$release"
    systemctl daemon-reload
    udevadm control --reload-rules
else
    /sbin/depmod -b "$root" -a "$release"
fi
echo "Installed Marble peripherals in $root"
