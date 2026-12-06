#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

die() { echo "marble-usb-mode: $*" >&2; exit 1; }

[ "$#" = 3 ] && [ "$2" = --root ] || die "usage: $0 --dry-run|--install|--rollback --root OFFLINE_ROOT"
operation=$1
bundle=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH= cd -- "$3" && pwd -P)
[ "$root" != / ] || die "mount the target root offline before staging or rolling back"
grep -Fxq VERSION_ID=5.3.0.22 "$root/etc/sailfish-release" || die "unexpected Sailfish release"
[ -x "$root/usr/sbin/usb_moded" ] &&
    [ -x "$root/usr/libexec/policy-updater" ] &&
    [ -x "$root/usr/local/libexec/marble-usb-ecm-setup" ] &&
    [ -x "$root/usr/local/libexec/marble-dropbearmulti" ] ||
    die "expected Sailfish and Marble ECM recovery files are missing"

rollback=$root/var/lib/marble-usb-moded-v1
selector=etc/marble-usb-moded/enabled
confirmation=etc/marble-usb-moded/confirmed

restore() {
    # The selector is restored first so that a subsequent boot uses the old controller.
    while IFS= read -r path; do
        if [ -e "$rollback/before/$path" ] || [ -L "$rollback/before/$path" ]; then
            rm -f "$root/$path"
            cp -a "$rollback/before/$path" "$root/$path"
        else
            rm -f "$root/$path"
        fi
    done < "$rollback/paths"
    rm -rf -- "$rollback"
}

case "$operation" in
    --dry-run|--install)
        (cd "$bundle"; sha256sum -c SHA256SUMS)
        if [ -f "$rollback/paths" ]; then
            die "a saved installation is present. Roll back before restaging"
        fi
        ;;
    --rollback) [ -f "$rollback/paths" ] || die "no installation snapshot" ;;
    *) die "unsupported operation $operation" ;;
esac

if [ "$operation" = --dry-run ]; then
    cat "$bundle/payload.list"
    printf '%s\n' "$selector" 'No files changed'
    exit 0
fi

[ "$(id -u)" = 0 ] || die "root is required to preserve target ownership"
# Lock the offline root directory without leaving another file in it.
exec 9<"$root"
flock -x 9
case "$operation" in
    --rollback)
        [ -f "$rollback/paths" ] || die "no installation snapshot"
        restore
        echo "Prior Marble USB and policy files restored"
        exit 0
        ;;
esac

# Keep runtime settings that the stock daemon may migrate or rewrite.
# MDM policy value storage is owned by the policy manager and is preserved.
mkdir "$rollback"
trap 'if [ ! -f "$rollback/paths" ]; then rm -rf -- "$rollback"; else restore; fi' EXIT
trap 'exit 1' HUP INT TERM
{
    printf '%s\n' "$selector" "$confirmation"
    cat "$bundle/payload.list"
    printf '%s\n' etc/usb-moded/usb-moded.ini var/lib/usb-moded/usb-moded.ini
} > "$rollback/paths.pending"
while IFS= read -r path; do
    if [ -e "$root/$path" ] || [ -L "$root/$path" ]; then
        [ -f "$root/$path" ] || [ -L "$root/$path" ] || die "unexpected path type at $path"
        install -d -m 0700 "$rollback/before/$(dirname -- "$path")"
        cp -a "$root/$path" "$rollback/before/$path"
    fi
done < "$rollback/paths.pending"
mv "$rollback/paths.pending" "$rollback/paths"

while IFS= read -r path; do
    mode=0644
    case "$path" in usr/local/libexec/*) mode=0755 ;; esac
    install -d -m 0755 "$root/$(dirname -- "$path")"
    rm -f "$root/$path"
    install -m "$mode" "$bundle/payload/$path" "$root/$path"
done < "$bundle/payload.list"
install -d -m 0755 "$root/etc/marble-usb-moded"
rm -f "$root/$confirmation"
install -m 0644 /dev/null "$root/$selector"
trap - EXIT HUP INT TERM
echo "Marble USB controller staged for an unconfirmed trial at the next boot"
