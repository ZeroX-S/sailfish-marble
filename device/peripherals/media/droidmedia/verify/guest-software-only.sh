#!/bin/sh
# Disposable HVF gate for upgrading the affected -1 package with VPU files absent.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
trap 'journalctl --no-pager -u "marble-droidmedia-codec@*.service" -n 80 || :; systemctl --force poweroff' EXIT
codec=/worker9a/guest-codec
candidate=/worker9a/marble-droidmedia-0.20260902.0-2.marble1.aarch64.rpm
release=5.10.245-gki-g992742f9cdcc
assert_vpu_absent() {
    test ! -e /lib/firmware/vpu20_4v.mbn
    test ! -L /lib/firmware/vpu20_4v.mbn
    for module in videocc_waipio msm_video; do
        test ! -e "/sys/module/$module"
        if modinfo -k "$release" -n "$module" >/dev/null 2>&1; then
            printf 'unexpected module on the guest kernel search path: %s\n' "$module" >&2
            exit 1
        fi
    done
    test ! -e /dev/video32
    test ! -e /dev/video33
}

assert_vpu_absent
"$codec" seed
rpm -q marble-droidmedia-0.20260902.0-1.aarch64
systemctl show -p Wants marble-droidmedia-codec.socket | grep -F marble-droidmedia-modules.service
systemctl stop marble-droidmedia-codec.socket
rpm -U --test "$candidate"
rpm -U "$candidate"
rpm -q marble-droidmedia-0.20260902.0-2.marble1.aarch64
rpm -V marble-droidmedia gstreamer1.0-droid
systemctl daemon-reload
test "$(systemctl show -p LoadState --value marble-droidmedia-modules.service)" = not-found
systemctl show -p Wants -p Requires -p After marble-droidmedia-codec.socket |
    tee /worker9a/socket-edges
if grep -Fq marble-droidmedia-modules.service /worker9a/socket-edges; then exit 1; fi
systemctl start marble-droidmedia-codec.socket
systemctl is-active marble-droidmedia-codec.socket
assert_vpu_absent
printf 'codec_upgrade_socket_without_vpu=passed\n'
"$codec" session
"$codec" check
assert_vpu_absent
"$codec" rollback
assert_vpu_absent
printf 'MARBLE_DROIDMEDIA_SOFTWARE_ONLY_QEMU_PASS\n'
