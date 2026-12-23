#!/bin/sh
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
data=/usr/share/marble-hadk2-dual/init-policy
pkg=$prefix$data
bb=$prefix/usr/libexec/marble-official/busybox
directory "$stage" && directory "$source" && directory "$pkg" ||fail stage
[ "$(stat -c %u:%g:%a "$stage")" = 0:0:755 ] &&
 [ "$(findmnt -nro FSTYPE --target "$stage")" = tmpfs ] ||fail stage-owner
plain "$stage/android.conf" && plain "$bb" && plain "$pkg/SHA256SUMS" ||fail inputs
echo "6068e64496c98ac7db5c7cd11138b3cc406c6b4f90abd2fb7d76e953816e3b97  $pkg/SHA256SUMS" |sha256sum -c - >/dev/null ||fail policy
(cd "$pkg"; sha256sum -c SHA256SUMS > /dev/null) ||fail policy
echo "a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  $bb" |sha256sum -c - >/dev/null ||fail busybox
if [ "$action" = --stage ] || [ "$action" = --view-stage ];then
    empty "$output" ||fail occupied
fi
# The Qualcomm provider checks a fixed power_supply/battery path before
# registration. Use a link in the Android tmpfs /dev. Keep enumeration intact.
provider=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
source_hash=796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08
result_hash=51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175
target=/dev/marble-health-qcom-battmgr-capacity
original=/sys/class/power_supply/battery/capacity
mount_line="lxc.mount.entry = /run/marble-halium/hardware-policy/health-capacity.so $provider none bind,ro,nosuid,nodev 0 0"
check_source(){
    (
        cd "$source" ||exit 1
        for p in vendor/lib64 vendor/lib64/hw vendor/etc/vintf vendor/etc/vintf/manifest odm odm/etc odm/etc/vintf;do
            directory "$p" ||exit 1
        done
        for file in "$provider" vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
            plain "$file" ||exit 1
        done
        [ "$(stat -c %u:%g:%a:%s "$provider")" = 0:0:644:88192 ] ||exit 1
        "$bb" sha256sum -s -c - <<PINS
$source_hash  $provider
d0a78aa9cc0d093ef76dbbcc2892e24ce265b0778f809f20bcc6388d86d8de24  vendor/etc/vintf/manifest_ukee.xml
771347ed8eeeca22ed98f490be200b4fb4fa37ad79a3ee0e7cba5e1ad0ee297d  odm/etc/vintf/manifest_marble.xml
d79a8058bf0dd9d4cf7bf65f6ef2f47c3fd9452e641ebc746465d619aabb509c  vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
PINS
    )
}
check_args(){
    # Verify input from the actual system or the private launch fixture.
    plain "$1" ||return 1
    awk '
      {for(i=1;i<=NF;i++){
           if($i=="--" || $i ~ /^androidboot[.]init_rc(=|$)/)bad=1
           if($i ~ /^marble[.]hardware_policy(=|$)/ && ($i!="marble.hardware_policy=1" || ++m!=1))bad=1
           if($i ~ /^androidboot[.]product[.]hardware[.]sku(=|$)/ && ($i!="androidboot.product.hardware.sku=marble" || ++h!=1))bad=1
           if($i ~ /^androidboot[.]product[.]vendor[.]sku(=|$)/ && ($i!="androidboot.product.vendor.sku=ukee" || ++v!=1))bad=1
       }}
      END{exit bad || NR!=1 || h!=1 || v!=1}' "$1"
}
capacity_file(){
    plain "$1" && [ "$(stat -c %u:%g:%a:%s:%h "$1")" = 0:0:644:88192:1 ] &&
    echo "$result_hash  $1" | "$bb" sha256sum -s -c -
}
make_capacity(){
    # One 40-byte, NUL-delimited literal in .rodata [23920,27577).
    # No instructions, relocations or other paths are changed. Never
    # open the source for writing, and reject any other donor version.
    from=$source/$provider
    destination=$1/health-capacity.so
    empty "$destination" && [ "${#target}" = 40 ] ||return 1
    [ "$("$bb" dd if="$from" bs=1 skip=26595 count=40 2>/dev/null)" = "$original" ] ||return 1
    (
       set -C
       { "$bb" head -c 26595 "$from" && printf '%s' "$target" && "$bb" tail -c +26636 "$from"; } > "$destination"
    ) ||return 1
    chmod 644 "$destination" ||return 1
    capacity_file "$destination" ||return 1
    printf '%s\n' "$mount_line" >>"$1/android.conf"
}

verify_result(){
    directory "$1" && [ "$(stat -c %u:%g:%a "$1")" = 0:0:700 ] ||return 1
    (
        cd "$1" ||exit 1
        [ "$(find . -type f|wc -l)" = 43 ] && [ "$(find . -type d|wc -l)" = 9 ] ||exit 1
        [ -z "$(find . ! -type f ! -type d -print -quit)" ] ||exit 1
        "$bb" sha256sum -s -c "$pkg/candidate.sha256" ||exit 1
        stat -c '%n|%u:%g:%a:%s' system/bin/on-post-data.sh system/etc/init/*.rc system/etc/init/hw/*.rc vendor/etc/init/*.rc |sort|cmp - "$pkg/output-modes" ||exit 1
        [ "$(stat -c %u:%g:%a android.conf)" = 0:0:600 ] ||exit 1
        capacity_file health-capacity.so ||exit 1
        { cat "$stage/android.conf" "$pkg/scope.conf" && printf '%s\n' "$mount_line"; } |cmp - android.conf ||exit 1
    )
}
if [ "$action" = --withdraw ] || [ "$action" = --view-withdraw ];then
    verify_result "$output" ||fail changed
    [ "$(stat -c %d "$output")" = "$(stat -c %d "$stage")" ] ||fail different-root
    rm -r -- "$output"
    empty "$output" ||fail retained
    echo 'policy_unpublished=1|owned=43'
    exit 0
fi
check_args "$prefix/proc/cmdline" ||fail sku
check_source ||fail health-input
if [ "$action" = --stage ]; then
    work=${MARBLE_POLICY_SCRATCH:-}
    directory "$work" && [ "$(stat -c %u:%g:%a "$work")" = 0:0:700 ] || fail scratch
else
    work=$(mktemp -d "$stage/.hardware.XXXXXXXX")
fi
case "$work" in "$stage"/.hardware.????????) ;;*)fail scratch;;esac
trap 'rm -r -- "$work"' EXIT
trap 'exit 52' HUP TERM INT
view=$work/empty
sandbox=$view/run/marble-halium
mkdir -p "$sandbox/root" "$view/bin" "$view${data%/*}"
cp -R "$pkg" "$view$data"
copy_policy="$view$data"
[ "$(stat -c %a "$sandbox")" = 700 ] && [ ! -e "$view/proc" ] && [ ! -e "$view/dev" ] ||fail sandbox
(
    cd "${prefix:-/}"
    while read -r digest path;do
        plain "$path" ||fail board-file
        mkdir -p "$view/${path%/*}"
        if [ "$path" = usr/share/marble-halium/android.conf ]; then
            sdsp=$prefix/run/marble-halium-sensors/dev/sdsp
            [ -c "$sdsp" ] && [ ! -L "$sdsp" ] ||fail sdsp-node
            code=$(stat -Lc %t:%T "$sdsp")
            number=$(printf '%d:%d' "0x${code%:*}" "0x${code#*:}")
            [ -n "$prefix" ] || [ "$number" = "$(cat /sys/class/misc/fastrpc-sdsp/dev)" ] ||fail sdsp-number
            printf '%s\n' "$number" >"$view/run/sdsp.node"
            awk -v sdsp="$number" -f "$pkg/sdsp.awk" "$path" >"$view/$path" ||fail sdsp-rules
        else
            cp "$path" "$view/$path"
        fi
    done < "$pkg/board.sha256"
    cd "$view"
    "$bb" sha256sum -s -c "$pkg/board.sha256" ||fail board-hash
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
    tar -cf "$work/source.tar" "$@"
)
(cd "$sandbox/root"; tar -xpf "$work/source.tar"; ln -s /system/system_ext system_ext)
env -i PATH=/usr/sbin:/usr/bin:/bin LC_ALL=C chroot "$view" /bin/sh "$data/stage.sh" --prepare
make_capacity "$sandbox/hardware-policy" ||fail capacity
check_source ||fail health-drift
verify_result "$sandbox/hardware-policy" ||fail mismatch
cmp "$sandbox/android.conf" "$stage/android.conf"
(cd "$source"; "$bb" sha256sum -s -c "$pkg/host.sha256")
(cd "$copy_policy"; "$bb" sha256sum -s -c SHA256SUMS)
empty "$output" ||fail occupied
# Both paths are on the same filesystem. Publish only the checked directory.
mv "$sandbox/hardware-policy" "$output"
echo 'policy_published=1|inputs=217|mounts=42|owner=0:0:700|base_unchanged=1'
