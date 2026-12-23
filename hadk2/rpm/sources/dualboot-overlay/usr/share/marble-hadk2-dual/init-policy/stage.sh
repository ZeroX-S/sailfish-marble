#!/bin/sh
# The package has no scriptlets or service. Assemble a separate launch config
# in an offline chroot containing just inputs and BusyBox. No Android commands.
set -eu
umask 077
export PATH=/bin LC_ALL=C
fail() { echo "stage_refused=$1" >&2; exit 40; }
absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
plain() { [ -f "$1" ] && [ ! -L "$1" ]; }
dir() { [ -d "$1" ] && [ ! -L "$1" ]; }
[ "$(id -u)" = 0 ] && [ "$#" = 1 ] || fail caller
case "$1" in --prepare|--revert) action=$1;; *) fail action;; esac
for p in /dev /proc /sys /init /run/systemd /run/dbus /run/marble-hardware;do
    absent "$p" || fail offline-only
done
data=/usr/share/marble-hadk2-dual/init-policy
stage=/run/marble-halium
source=$stage/root
final=$stage/hardware-policy
for p in /run "$stage" "$source" "$data" /run/marble-halium-sensors;do dir "$p" || fail directory; done
[ "$(stat -c %u:%g:%a "$stage")" = 0:0:700 ] || fail stage
cd "$data"
sha256sum -s -c SHA256SUMS || fail package
cd /
sha256sum -s -c "$data/board.sha256" || fail board
plain /run/sdsp.node && plain /run/binder.nodes && plain "$stage/android.conf" && plain /run/marble-halium-sensors/sscrpcd.rc || fail prepared
cd "$source"
for p in system system/etc system/etc/init system/etc/init/hw system/bin vendor vendor/etc vendor/etc/init system/system_ext system/system_ext/etc system/system_ext/etc/init;do
    dir "$p" || fail component
done
[ "$(readlink system_ext)" = /system/system_ext ] || fail system_ext
# In the outside view use the physical path. The absolute link is valid
# only in the guest. Verify the original sensor rc AND its LXC override.
set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
[ "$#" = 217 ] || fail count
for p in "$@";do plain "$p" || fail file-type; done
for p in system/product/etc/init/*.rc odm/etc/init/*.rc vendor/etc/init/hw/init.unknown.rc init.unknown.rc system/bin/app_process32 system/bin/app_process64 vendor/bin/install-recovery.sh;do
    absent "$p" || fail extra
done
sha256sum -s -c "$data/host.sha256" || fail inputs
# Compare all modes in one pass, including the GID of the post-data script.
stat -c '%n|%u:%g:%a:%s' "$@" | sort | cmp - "$data/modes" || fail metadata
cd "$stage"
# This delivery is specific to the verified graphics and sensor preparation.
# Only allow the three Binder device numbers to vary, as a consistent set.
scratch=$(mktemp /run/numbers.XXXXXXXX)
trap 'rm -f "$scratch"' EXIT
awk -v sdsp="$(cat /run/sdsp.node)" -f "$data/sdsp.awk" android.conf > "$scratch" || fail sdsp
normalized=$(mktemp /run/normalized.XXXXXXXX)
trap 'rm -f "$scratch" "$normalized"' EXIT
awk -f "$data/binder.awk" "$scratch" > "$normalized" || fail binder
check=$(sha256sum "$normalized")
rm -f "$scratch" "$normalized"
trap - EXIT
[ "${check%% *}" = "$(cat "$data/base.digest")" ] || fail order
verify() {
    dir "$1" && [ "$(stat -c %u:%g:%a "$1")" = 0:0:700 ] || return 1
    (
        cd "$1" || exit 1
        [ "$(find . -type f | wc -l)" -eq 42 ] || exit 1
        [ -z "$(find . ! -type d ! -type f)" ] || exit 1
        [ "$(find . -type d | wc -l)" -eq 9 ] || exit 1
        sha256sum -s -c "$data/candidate.sha256" || exit 1
        stat -c '%n|%u:%g:%a:%s' system/bin/on-post-data.sh system/etc/init/*.rc system/etc/init/hw/*.rc vendor/etc/init/*.rc | sort | cmp - "$data/output-modes" || exit 1
        plain android.conf && [ "$(stat -c %u:%g:%a android.conf)" = 0:0:600 ] || exit 1
        cat "$stage/android.conf" "$data/scope.conf" | cmp - android.conf || exit 1
    )
}
if [ "$action" = --revert ];then
    verify "$final" || fail occupied
    rm -rf "$final"
    absent "$final" || fail revert
    echo "stage=reverted|files=41|base_unchanged=1"
    exit
fi
absent "$final" || fail occupied
draft=$(mktemp -d "$stage/.policy.XXXXXXXX")
trap 'rm -rf "$draft"' EXIT
trap 'exit 51' HUP INT TERM
mkdir -p "$draft/system/bin" "$draft/system/etc/init/hw" "$draft/vendor/etc/init"
while read -r hash name;do
    case "$name" in system/bin/on-post-data.sh|system/etc/init/*.rc|vendor/etc/init/*.rc) ;;*) fail name;;esac
    absent "$draft/$name" || fail duplicate
    awk -f "$data/edits.awk" "$source/$name" "$data/edits/$name.lines" > "$draft/$name" || fail transform
    case "$name" in
      *.sh) chown 0:2000 "$draft/$name"; chmod 755 "$draft/$name"; sh -n "$draft/$name";;
      *) chmod 644 "$draft/$name";;
    esac
done < "$data/candidate.sha256"
cat "$stage/android.conf" "$data/scope.conf" > "$draft/android.conf"
verify "$draft" || fail candidate
absent "$final" || fail occupied
mv "$draft" "$final"
trap - EXIT
echo "stage=prepared|inputs=217|files=41|config=separate|activation=0"
