#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
trap 'sync; /fixture/busybox poweroff -f' EXIT
mount -t proc proc /proc
mount -t sysfs sysfs /sys
[ -c /dev/kmsg ] || mount -t devtmpfs devtmpfs /dev
printf '8\n' > /proc/sys/kernel/printk
pack=/vpu20
logroot=/var/log/marble-vpu20
probe=$pack/probe-vpu20-traced.sh
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]
[ "$(uname -m)" = aarch64 ]
cat /proc/cmdline

assert_absent() {
    [ ! -d /sys/module/videocc_waipio ]
    [ ! -d /sys/module/msm_video ]
}

reject() {
    expected=$1
    shift
    if "$@" > /reject.log 2>&1; then
        echo "unexpected success: $*"
        exit 1
    fi
    cat /reject.log
    grep -Fq "$expected" /reject.log
}

clean_log() {
    dmesg > /var/log/guest-dmesg
    if grep -Ei 'Kernel panic|Oops:|BUG:|WARNING: CPU|Unable to handle kernel|SError Interrupt|slab-out-of-bounds|use-after-free|refcount_t:' /var/log/guest-dmesg; then
        echo "guest kernel reported a fault"
        exit 1
    fi
}

[ "$(findmnt -T /var/log -rn -o FSTYPE)" = ext4 ]
assert_absent
if ! grep -qw vpu20_faults /proc/cmdline; then
    reject 'preload and verify the external dependency clk-qcom separately'         "$probe" --stage videocc --accept-reset-risk --qemu-fixture
fi
while IFS= read -r provider; do
    insmod "$provider"
done < /providers/load-order
cat /proc/modules > /baseline-modules

if grep -qw vpu20_faults /proc/cmdline; then
    insmod /fixture/qemu-clock-fixture.ko
    for trial in 1 2; do
        echo "fault trial $trial"
        insmod "$pack/kmods/videocc-waipio.ko"
        for addr in aaf0000 abf0000 acf0000; do
            pdev=/sys/bus/platform/devices/$addr.clock-controller
            [ -d "$pdev" ]
            [ ! -L "$pdev/driver" ]
            if [ -r "$pdev/power/runtime_usage" ]; then
                [ "$(cat "$pdev/power/runtime_usage")" = 0 ]
            fi
            [ "$(cat "$pdev/power/runtime_status")" = unsupported ]
        done
        rmmod videocc_waipio
    done
    rmmod qemu_clock_fixture
    assert_absent
    cmp /baseline-modules /proc/modules
    clean_log
    [ "$(grep -c 'fixture: injected clk_prepare -EIO' /var/log/guest-dmesg)" = 2 ]
    [ "$(grep -c 'fixture: injected clk_enable -EIO' /var/log/guest-dmesg)" = 2 ]
    [ "$(grep -c 'fixture: unprepared iface after clk_enable failure' /var/log/guest-dmesg)" = 2 ]
    [ "$(grep -c 'runtime resume failed before VideoCC MMIO' /var/log/guest-dmesg)" = 4 ]
    [ "$(grep -c 'getting iface failed' /var/log/guest-dmesg)" = 2 ]
    if grep -Eq 'vpu20 videocc: (iface ready|PLL[01]|AHB gate|XO gate|clock/reset provider register|probe complete)' /var/log/guest-dmesg; then
        echo 'VideoCC reached the MMIO path after fixture failure'
        exit 1
    fi
    echo VPU20_HVF_CLOCK_FAULTS_PASS
    exit 0
fi

reject 'usage:' "$probe" --stage videocc
reject 'usage:' "$probe" --stage videocc --accept-reset-risk --stage vidc
reject 'Cape VideoCC platform device missing' "$probe" --stage videocc --accept-reset-risk --dry-run
reject 'complete the VideoCC stage first' "$probe" --stage vidc --accept-reset-risk --qemu-fixture
assert_absent
mkdir -m 700 "$logroot"
mount -t tmpfs -o mode=0700 tmpfs "$logroot"
reject 'logs require a block-backed mount' "$probe" --stage videocc --accept-reset-risk --qemu-fixture
umount "$logroot"
rmdir "$logroot"

cp -r "$pack" /tampered
printf 'changed\n' >> /tampered/kmods/videocc-waipio.ko
reject 'bundle checksum verification failed' /tampered/probe-vpu20-traced.sh --stage videocc --accept-reset-risk --qemu-fixture
"$probe" --stage videocc --accept-reset-risk --qemu-fixture --dry-run
assert_absent
[ ! -e "$logroot" ]
mkdir -m 700 "$logroot"
(
    flock -n 9
    reject 'another VPU20 trial is active' "$probe" --stage videocc --accept-reset-risk --qemu-fixture
) 9>"$logroot/.lock"
assert_absent

for trial in 1 2; do
    echo "lifecycle trial $trial"
    "$probe" --stage videocc --accept-reset-risk --qemu-fixture
    [ -d /sys/module/videocc_waipio ]
    [ ! -d /sys/module/msm_video ]
    [ -d /sys/bus/platform/drivers/video_cc-waipio ]
    reject 'videocc_waipio is already present' "$probe" --stage videocc --accept-reset-risk --qemu-fixture
    mv "$logroot/videocc.receipt" /verified-receipt
    printf 'different-boot\n' > "$logroot/videocc.receipt"
    reject 'no successful VideoCC stage for this boot and bundle' "$probe" --stage vidc --accept-reset-risk --qemu-fixture
    mv /verified-receipt "$logroot/videocc.receipt"
    "$probe" --stage vidc --accept-reset-risk --qemu-fixture --dry-run
    [ ! -d /sys/module/msm_video ]
    "$probe" --stage vidc --accept-reset-risk --qemu-fixture
    [ -d /sys/module/msm_video ]
    [ -d /sys/module/videocc_waipio ]
    [ -d /sys/bus/platform/drivers/msm_vidc_v4l2 ]
    reject 'msm_video is already present' "$probe" --stage vidc --accept-reset-risk --qemu-fixture
    [ "$(cat /sys/module/msm_video/refcnt)" = 0 ]
    [ "$(cat /sys/module/videocc_waipio/refcnt)" = 0 ]
    rmmod msm_video
    rmmod videocc_waipio
    assert_absent
    [ ! -e /sys/bus/platform/drivers/msm_vidc_v4l2 ]
    [ ! -e /sys/bus/platform/drivers/video_cc-waipio ]
    [ ! -e /dev/video32 ]
    [ ! -e /dev/video33 ]
    cmp /baseline-modules /proc/modules
done
for dir in "$logroot"/videocc.* "$logroot"/vidc.*; do
    [ -d "$dir" ] || continue
    [ ! -e "$dir/tracefs" ]
    for log in "$dir/ftrace" "$dir/dmesg-live"; do
        grep -q 'before insmod' "$log"
        grep -Eq 'after insmod (videocc_waipio|msm_video) rc=0' "$log"
        grep -q 'stage complete' "$log"
    done
    grep -Eq 'module_load: (videocc_waipio|msm_video)' "$dir/ftrace"
    grep -q 'platform driver register result=0' "$dir/dmesg-live"
    [ ! -s "$dir/insmod.log" ]
done
clean_log
echo VPU20_HVF_LIFECYCLE_PASS
