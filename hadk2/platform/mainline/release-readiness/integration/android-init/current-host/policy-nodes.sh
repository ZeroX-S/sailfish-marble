#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
[ "$(rpm -q adaptation-marble-init-policy)" = adaptation-marble-init-policy-0.1-1.current1.aarch64 ]
echo "kgsl=$(cat /sys/class/kgsl/kgsl-3d0/dev)"
echo "gpu=$(readlink -f /sys/class/kgsl/kgsl-3d0/device)"
echo "generator=$(sha256sum /usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh|cut -c1-64)"
echo "config_path=$(stat -Lc %u:%g:%a:%s /usr/share/marble-halium/android.conf)"
echo "dir=$(stat -Lc %u:%g:%a /run/marble-halium)"
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-init-policy
echo "policy_sha=$(sha256sum /usr/share/marble-init-policy/SHA256SUMS|cut -c1-64)"
echo "kgsl_path=$(stat -Lc %t:%T /run/marble-hwc2-prepare/dev/kgsl-3d0)"
awk '{for(i=1;i<=NF;i++) if($i ~ /^androidboot[.]product[.](hardware|vendor)[.]sku=/)print $i}' /proc/cmdline
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
