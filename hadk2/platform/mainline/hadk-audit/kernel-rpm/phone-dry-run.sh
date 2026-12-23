#!/bin/sh
# Test the exact archived base module package, never install it on a live target.
set -eu
export LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$(uname -r)" = 7.2.8 ]
[ "$(sha256sum "$PROBE" |cut -d' ' -f1)" = 98f49c85258555627f38245be794e6ff307a0860dc0069406d2a19668e7c8cec ]
[ "$(rpm -qp --qf '%{NEVRA}' "$PROBE")" = kernel-adaptation-halium-marble-modules-7.2.8-1.aarch64 ]
[ "$(rpm -qpl "$PROBE"|wc -l)" = 1353 ]
[ -z "$(rpm -qp --scripts "$PROBE")" ]
rpm -K --nosignature "$PROBE"
rpm -qp --qf '[%{FILEDIGESTS}  %{FILENAMES}\n]' "$PROBE" | /usr/libexec/marble-official/busybox sha256sum -s -c -
echo module_payload_valid=1353
/usr/libexec/marble-official/busybox timeout -k 3 50 rpm -Uvh --test "$PROBE"
if rpm -q kernel-adaptation-halium-marble-modules >/dev/null;then exit 1;fi
echo 'module_rpm_test=pass|installed=0|writes_to_modules=0'
