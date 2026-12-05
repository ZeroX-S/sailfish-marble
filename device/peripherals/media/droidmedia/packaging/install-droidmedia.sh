#!/bin/sh
# Run only on the correct Marble release or its disposable HVF fixture.
set -eu
pack=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
release=5.10.245-gki-g992742f9cdcc
state=/var/lib/marble-droidmedia-install
lock=/run/lock/marble-droidmedia-install
module_dir=/lib/modules/$release/extra/marble-droidmedia
firmware=/lib/firmware/vpu20_4v.mbn
vendor=/mnt/marble-hal/vendor/firmware/vpu20_4v.mbn
codec=marble-droidmedia-0.20260902.0-1.aarch64
plugin=gstreamer1.0-droid-0.20260928.0-1.marble1.aarch64
socket=marble-droidmedia-codec.socket

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

owned() {
    [ -f "$state/$1" ]
}

present() {
    rpm -q "$1" >/dev/null 2>&1
}

assert_release() {
    [ "$(uname -r)" = "$release" ] || fail "expected kernel $release"
    grep -qx 'VERSION_ID=5.3.0.22' /etc/os-release || fail 'expected Sailfish OS 5.3.0.22'
}

rollback() {
    [ -d "$state" ] || return 0
    set --
    for name in "$plugin" "$codec"; do
        if owned "$name" && present "$name"; then
            set -- "$@" "$name"
        fi
    done
    if [ "$#" -gt 0 ]; then
        rpm -e --test "$@"
    fi

    systemctl disable --now "$socket" || ! systemctl is-active --quiet "$socket"
    systemctl stop 'marble-droidmedia-codec@*.service'
    systemctl stop marble-droidmedia-modules.service || ! systemctl is-active --quiet marble-droidmedia-modules.service
    for module in msm_video videocc-waipio; do
        if owned "$module.ko" && [ -f "$module_dir/$module.ko" ]; then
            (cd "$module_dir" && sha256sum -cs "$state/$module.ko") ||
                fail "refusing to remove a changed module $module_dir/$module.ko"
            name=$(printf '%s' "$module" | tr '-' '_')
            if [ -d "/sys/module/$name" ]; then
                rmmod "$name"
            fi
            unlink "$module_dir/$module.ko"
        fi
    done
    depmod "$release"
    if owned firmware && [ -L "$firmware" ]; then
        [ "$(readlink "$firmware")" = "$vendor" ] || fail "refusing to remove a changed firmware link"
        unlink "$firmware"
    fi
    if [ "$#" -gt 0 ]; then
        rpm -e "$@"
    fi
    systemctl daemon-reload
    for record in "$state"/*; do
        [ ! -f "$record" ] || unlink "$record"
    done
    rmdir "$state"
    printf 'marble_droidmedia=rolled_back\n'
}

plan() {
    (cd "$pack" && sha256sum -c SHA256SUMS)
    [ ! -d "$state" ] || fail "existing transaction at $state"
    if present marble-droidmedia; then
        fail 'marble-droidmedia already installed outside this transaction'
    fi
    for file in /usr/lib64/libhybris-common.so.1 /usr/lib64/libdroidmedia.so /etc/gst-droid/gstdroidcodec.conf; do
        [ ! -e "$file" ] && [ ! -L "$file" ] || fail "existing file $file"
    done
    if present gstreamer1.0-droid && ! present "$plugin"; then
        fail "existing GStreamer droid version differs from $plugin"
    fi
    if [ -e "$firmware" ] || [ -L "$firmware" ]; then
        [ "$(readlink "$firmware")" = "$vendor" ] || fail "existing firmware at $firmware"
    fi
    [ -r "$vendor" ] || fail "missing $vendor"
    printf '%s  %s\n' fbbf60b7f64d91e926d4b158f5b3db2902488701fcc80bc08e11368bdf69415f "$vendor" |
        sha256sum -c -
    for m in msm_video videocc-waipio; do
        modinfo -F vermagic "$pack/kmods/$m.ko" | grep -Fq "$release SMP "
        # Preserve an existing provider for either name. A differing installed
        # module must be resolved before a new one can take its place.
        installed=$(modinfo -k "$release" -n "$m" 2>/dev/null || :)
        if [ -n "$installed" ]; then
            cmp -s "$pack/kmods/$m.ko" "$installed" || fail "existing module differs: $installed"
        fi
    done
    if present "$plugin"; then
        rpm -U --test "$pack/rpms/$codec.rpm"
    else
        rpm -U --test "$pack/rpms/$codec.rpm" "$pack/rpms/$plugin.rpm"
    fi
}

[ "$#" -le 1 ] || fail "usage: $0 [--test|--install|--rollback]"
[ "$(id -u)" -eq 0 ] || fail 'root required'
assert_release
mkdir -p /run/lock
mkdir "$lock" || fail 'codec installation or rollback is already running'
trap 'rmdir "$lock"' EXIT
case ${1:---test} in
    --test) plan; exit 0 ;;
    --rollback) rollback; exit 0 ;;
    --install) ;;
    *) fail "usage: $0 [--test|--install|--rollback]" ;;
esac
# A release marker is issued by the full acceptance gate only.
[ -f "$pack/RELEASE-CHECK" ] &&
    grep -qx MARBLE_DROIDMEDIA_QEMU_PASS "$pack/RELEASE-CHECK" ||
    fail 'this bundle has no full acceptance result'
plan
umask 077
mkdir "$state"
touch "$state/$codec"
if ! present "$plugin"; then
    touch "$state/$plugin"
fi
for m in msm_video videocc-waipio; do
    if ! modinfo -k "$release" -n "$m" >/dev/null 2>&1; then
        (cd "$pack/kmods" && sha256sum "$m.ko") > "$state/$m.ko"
    fi
done
if [ ! -L "$firmware" ]; then
    touch "$state/firmware"
fi

set -- "$pack/rpms/$codec.rpm"
if owned "$plugin"; then
    set -- "$@" "$pack/rpms/$plugin.rpm"
fi
rpm -Uvh "$@"
mkdir -p "$module_dir" /lib/firmware
for m in msm_video videocc-waipio; do
    if owned "$m.ko"; then
        install -m 644 "$pack/kmods/$m.ko" "$module_dir/$m.ko.new"
        mv "$module_dir/$m.ko.new" "$module_dir/$m.ko"
    fi
done
if owned firmware; then
    ln -s "$vendor" "$firmware"
fi
depmod "$release"
systemctl daemon-reload
systemctl enable --now "$socket"
rpm -V "$codec" "$plugin"
printf 'marble_droidmedia=installed\n'
