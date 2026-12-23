#!/bin/sh
export COPYFILE_DISABLE=1
# Assemble the policy after graphics, sensors, codec and Binder preparation.
# The actual policy compiler executes in an empty scratch root, even at boot.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
fail(){ printf 'policy_error=%s\n' "$1" >&2;exit 49; }
plain(){ [ -f "$1" ] && [ ! -L "$1" ]; }
empty(){ [ ! -e "$1" ] && [ ! -L "$1" ]; }
directory(){ [ -d "$1" ] && [ ! -L "$1" ]; }
[ "$(id -u)" = 0 ] ||fail uid
[ "$#" -ge 1 ] ||fail arguments
case "$1" in
 --stage|--withdraw)
    [ "$#" = 1 ] ||fail arguments
    [ "$(uname -r)" = 7.2.8-marble-hadk2 ] && plain /run/marble-hardware ||fail kernel
    tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble ||fail board
    grep -Fxq ID=sailfishos /etc/sailfish-release && grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release ||fail os
    [ "$(awk -f /usr/libexec/marble-policy-launch/select.awk /proc/cmdline)" = candidate ] ||fail selector
    [ "$(lxc-info -n android -sH)" = STOPPED ] ||fail running
    prefix=
    ;;
 --view-stage|--view-withdraw)
    [ "$#" = 2 ] ||fail arguments
    case "$2" in /run/mbl-estage.????????/ram/try/view) ;;*)fail test-root;;esac
    [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||fail test-namespace
    [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ] ||fail test-network
    [ "$(realpath "$2")" = "$2" ] && [ "$(findmnt -nro FSTYPE --target "$2")" = tmpfs ] ||fail test-storage
    prefix=$2
    ;;
 *)fail arguments;;
esac
action=$1
stage=$prefix/run/marble-halium
output=$stage/hardware-policy
source=$stage/root
data=/usr/share/marble-init-policy
pkg=$prefix$data
bb=$prefix/usr/libexec/marble-official/busybox
directory "$stage" && directory "$source" && directory "$pkg" ||fail stage
[ "$(stat -c %u:%g:%a "$stage")" = 0:0:755 ] &&
 [ "$(findmnt -nro FSTYPE --target "$stage")" = tmpfs ] ||fail stage-owner
plain "$stage/android.conf" && plain "$bb" && plain "$pkg/SHA256SUMS" ||fail inputs
echo "2affde9924f8a00d019c56bb849d8c802fab79c5556d06d790cd67027c8313ef  $pkg/SHA256SUMS" |sha256sum -c - >/dev/null ||fail policy
(cd "$pkg"; sha256sum -c SHA256SUMS > /dev/null) ||fail policy
echo "a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  $bb" |sha256sum -c - >/dev/null ||fail busybox
if [ "$action" = --stage ] || [ "$action" = --view-stage ];then
    empty "$output" ||fail occupied
fi
verify_result(){
    directory "$1" && [ "$(stat -c %u:%g:%a "$1")" = 0:0:700 ] ||return 1
    (
        cd "$1" ||exit 1
        [ "$(find . -type f|wc -l)" = 42 ] && [ "$(find . -type d|wc -l)" = 9 ] ||exit 1
        [ -z "$(find . ! -type f ! -type d -print -quit)" ] ||exit 1
        "$bb" sha256sum -s -c "$pkg/candidate.sha256" ||exit 1
        stat -c '%n|%u:%g:%a:%s' system/bin/on-post-data.sh system/etc/init/*.rc system/etc/init/hw/*.rc vendor/etc/init/*.rc |sort|cmp - "$pkg/output-modes" ||exit 1
        [ "$(stat -c %u:%g:%a android.conf)" = 0:0:600 ] ||exit 1
        cat "$stage/android.conf" "$pkg/scope.conf"|cmp - android.conf ||exit 1
    )
}
if [ "$action" = --withdraw ] || [ "$action" = --view-withdraw ];then
    verify_result "$output" ||fail changed
    [ "$(stat -c %d "$output")" = "$(stat -c %d "$stage")" ] ||fail different-root
    rm -r -- "$output"
    empty "$output" ||fail retained
    echo 'policy_unpublished=1|owned=42'
    exit 0
fi
work=$(mktemp -d "$stage/.hardware.XXXXXXXX")
case "$work" in "$stage"/.hardware.????????) ;;*)fail scratch;;esac
trap 'rm -r -- "$work"' EXIT
trap 'exit 52' HUP TERM INT
view=$work/empty
sandbox=$view/run/marble-halium
mkdir -p "$sandbox/root" "$view/bin" "$view/usr/share"
cp -R "$pkg" "$view/usr/share/"
copy_policy="$view$data"
[ "$(stat -c %a "$sandbox")" = 700 ] && [ ! -e "$view/proc" ] && [ ! -e "$view/dev" ] ||fail sandbox
(
    cd "${prefix:-/}"
    "$bb" sha256sum -s -c "$pkg/board.sha256" ||fail board-hash
    while read -r digest path;do
        plain "$path" ||fail board-file
        mkdir -p "$view/${path%/*}"
        cp "$path" "$view/$path"
    done < "$pkg/board.sha256"
)
cp "$bb" "$view/bin/busybox";chmod 755 "$view/bin/busybox"
for n in awk cat chmod chown cmp find id mkdir mktemp mv readlink rm sh sha256sum sort stat wc;do
    ln -s busybox "$view/bin/$n"
done
cp "$stage/android.conf" "$sandbox/android.conf"
for n in binder hwbinder vndbinder;do
    [ -c "/dev/$n" ] ||fail binder
    code=$(stat -Lc %t:%T "/dev/$n")
    printf '%s %d:%d\n' "$n" "0x${code%:*}" "0x${code#*:}" >>"$view/run/binder.nodes"
done
(
    cd "$source"
    for path in system system/bin system/etc system/etc/init system/etc/init/hw system/system_ext system/system_ext/etc system/system_ext/etc/init vendor vendor/etc vendor/etc/init;do
        directory "$path" ||fail component
    done
    [ "$(readlink system_ext)" = /system/system_ext ] ||fail system_ext
    set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
    [ "$#" = 217 ] ||fail count
    for p in "$@";do plain "$p" ||fail type; done
    for p in system/product/etc/init/*.rc odm/etc/init/*.rc vendor/etc/init/hw/init.unknown.rc init.unknown.rc system/bin/app_process32 system/bin/app_process64 vendor/bin/install-recovery.sh;do
        empty "$p" ||fail extra
    done
    "$bb" sha256sum -s -c "$pkg/host.sha256" ||fail source
    tar --exclude='._*' --exclude='.DS_Store' -cf "$work/source.tar" "$@"
)
(cd "$sandbox/root"; tar -xpf "$work/source.tar"; ln -s /system/system_ext system_ext)
env -i PATH=/usr/sbin:/usr/bin:/bin LC_ALL=C chroot "$view" /bin/sh "$data/stage.sh" --prepare
verify_result "$sandbox/hardware-policy" ||fail mismatch
cmp "$sandbox/android.conf" "$stage/android.conf"
(cd "$source"; "$bb" sha256sum -s -c "$pkg/host.sha256")
(cd "$copy_policy"; "$bb" sha256sum -s -c SHA256SUMS)
empty "$output" ||fail occupied
# Both paths are on the same filesystem. Publish only the checked directory.
mv "$sandbox/hardware-policy" "$output"
echo 'policy_published=1|inputs=217|mounts=41|owner=0:0:700|base_unchanged=1'
