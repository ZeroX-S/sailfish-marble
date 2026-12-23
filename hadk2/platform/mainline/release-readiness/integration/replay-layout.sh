#!/bin/bash
# Single-process checks of the records and the small offline layout fixture.
# No SSH, VM, network, build, RPM transactions or large disk image reads.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../../../../../.." && pwd -P)
w="$root/work/marble-mainline"
out="$w/standalone-20261219"
kernel="$here/../kernel/power-abi"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
verify(){
 local tool=$1 output=$2
 shift 2
 nice -n 15 python3 -B "$tool" "$@" > "$tmp/receipt"
 cmp "$tmp/receipt" "$output"
 printf 'verified=%s\n' "${output##*/}"
}
verify "$here/check-serial.py" "$w/serial-build-policy-20261219/serial-audit.json" "$w/serial-build-policy-20261219"
stage2="$here/android-init/second-stage"
ten="$w/halium-loops-20261219"
verify "$stage2/proof.py" "$ten/proof.json" "$ten"
verify "$stage2/verify10.py" "$ten/runtime10.json" "$ten"
verify "$stage2/verify-rpm.py" "$ten/transaction.json" "$ten"
verify "$stage2/verify-full.py" "$ten/clean10.json" "$ten" case2
verify "$stage2/verify-full.py" "$ten/jobs10.json" "$ten" --first case3
verify "$stage2/verify-full.py" "$ten/switch10.json" "$ten" --switch case4
verify "$stage2/gate10.py" "$ten/gate10.json" --check "$ten"
verify "$stage2/first-gate.py" "$ten/first-gate.json" "$ten" --check
verify "$stage2/donor-verify.py" "$ten/donor.json" "$ten"
verify "$stage2/report.py" "$ten/summary.json" "$ten"
fresh9="$w/empty-image-20261219"
verify "$here/empty-image/verify.py" "$fresh9/verified.json" "$fresh9"
verify "$here/empty-image/compare.py" "$fresh9/deltas.json" "$fresh9"
verify "$here/empty-image/test-mounts.py" "$fresh9/mounts.json"
verify "$here/empty-image/activation.py" "$fresh9/activation.json" --check "$fresh9"
pair9="$w/paired-trial-20261219"
verify "$here/trial/db-check.py" "$pair9/db.json" "$pair9"
verify "$here/trial/test-runtime.py" "$pair9/runtime.json" "$pair9"
verify "$here/trial/verify.py" "$pair9/verified.json" "$pair9"
verify "$here/trial/compose.py" "$pair9/clean.json" --check "$pair9"
verify "$here/trial/profile.py" "$pair9/profile.json" "$pair9"
launch="$w/init-runtime-20261219"
verify "$here/android-init/harness/validate.py" "$launch/verified.json" "$launch"
verify "$here/android-init/harness/joint-proof.py" "$launch/verified-joint.json" "$launch"
verify "$here/android-init/harness/unit-proof.py" "$launch/verified-unit.json" "$launch"
heat="$w/power-session-20261219"
verify "$here/monitor/session/verify.py" "$heat/verified.json" "$heat"
verify "$here/monitor/session/joint-proof.py" "$heat/verified-joint.json" "$heat"
verify "$here/monitor/session/verify-installed.py" "$heat/installed.json" "$heat"
csd="$w/csd-20261219"
verify "$here/../system/csd/verify.py" "$csd/verified.json" "$csd"
gallery="$w/gallery-20261219"
verify "$here/../video/gallery/audit.py" "$gallery/verified.json" "$gallery"
rates="$w/display-rates-20261219"
verify "$here/../graphics/refresh/physical.py" "$rates/physical.json" "$rates"
verify "$here/../graphics/refresh/audit.py" "$rates/verified.json" "$rates"
graphics="$w/graphics-client-20261219"
verify "$here/../graphics/client/audit.py" "$graphics/verified.json" "$graphics"
verify "$here/../graphics/client/calculation.py" "$graphics/verified-calc.json" "$graphics"
verify "$here/../graphics/client/proof-image.py" "$graphics/picture.json" "$graphics"
early="$w/early-log-20261219"
verify "$here/early-log/verify.py" "$early/verified.json" "$early"
verify "$here/early-log/timeline.py" "$early/timeline.json" "$early"
wd="$w/watchdog-20261219"
verify "$here/../kernel/watchdog/derive.py" "$wd/patches.json" "$wd"
verify "$here/../kernel/watchdog/board.py" "$wd/hardware.json" "$wd"
verify "$here/../kernel/watchdog/verify.py" "$wd/verified.json" "$wd"
delivery="$w/init-delivery-20261219"
verify "$here/android-init/delivery/receipts.py" "$delivery/verified.json" "$delivery"
verify "$here/android-init/delivery/audit.py" "$delivery/verified-joint.json" "$delivery"
handoff="$w/init-handoff-20261219"
verify "$here/android-init/handoff/verify-health.py" "$handoff/verified-health.json" "$handoff"
verify "$here/android-init/handoff/audit.py" "$handoff/verified.json" "$handoff"
verify "$here/android-init/handoff/verify-roles.py" "$handoff/verified-roles.json" "$handoff"
verify "$here/android-init/delivery/verify-progress.py" "$delivery/verified-progress.json" "$delivery"
android="$w/android-init-20261219"
verify "$here/android-init/analyze.py" "$android/catalog.json" "$android"
verify "$here/android-init/verify.py" "$android/verified.json" "$android"
verify "$here/android-init/health.py" "$android/health-checks.json" "$w/integration-20261219"
nice -n 19 python3 -B "$here/test-boot.py" "$w/integration-20261219"
light="$w/sensor-events-20261219"
verify "$here/../als/events/verify.py" "$light/verified.json" "$light"
verify "$here/../als/events/verify-policy.py" "$light/verified-policy.json" "$light"
verify "$here/../als/events/verify-joint.py" "$light/verified-joint.json" "$light"
verify "$here/../als/events/verify-binder-path.py" "$light/verified-binder.json" "$light"
sensor="$w/monitor-lifecycle-20261219"
verify "$here/monitor/lifecycle/verify.py" "$sensor/verified.json" "$sensor"
verify "$here/monitor/lifecycle/verify-pair.py" "$sensor/board-verified.json" "$sensor"
verify "$here/../mtp/power/verify.py" "$w/usb-supply-20261219/verified.json" "$w/usb-supply-20261219"
verify "$here/charge/verify.py" "$w/charge-20261219/verified.json" "$w/charge-20261219"
verify "$here/verify-assembly.py" "$out/archive-replay.json" "$w"
verify "$kernel/verify-clean.py" "$w/clean-kernel-20261219/verified.json" "$w/clean-kernel-20261219"
verify "$kernel/serial-stages.py" "$w/clean-kernel-20261219/serial-inputs.json" --check
for pair in receipts:receipts layout:layout verify-wake:wake verify-defaults:defaults;do
 verify "$here/standalone/${pair%:*}.py" "$out/${pair#*:}.json" "$out"
done
guard="$w/confirmation-20261219"
verify "$here/standalone/test-layout.py" "$guard/held-layout.json" "$out"
verify "$here/confirmation/verify.py" "$guard/verified.json" "$guard"
echo 'offline_layout=verified|hardware_boot=0|phone_contact=0|vm_started=0|disk_rehashed=0|release_accepted=0'
