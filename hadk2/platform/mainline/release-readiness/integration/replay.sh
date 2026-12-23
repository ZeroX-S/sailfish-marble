#!/bin/bash
# Host verification only. Read-only against the evidence tree, no SSH, no VM.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../../../../.." && pwd)
d="$root/work/marble-mainline/integration-20261219"
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
cd "$root"
python3 -B "$here/verify.py" "$d" > "$t/early"
cmp "$t/early" "$d/initial-verified.json"
python3 -B "$here/monitor/verify.py" "$d" > "$t/monitor"
cmp "$t/monitor" "$d/monitor/verified.json"
python3 -B "$here/latest.py" "$d" > "$t/final"
cmp "$t/final" "$d/verified.json"
python3 -B "$here/factory-led.py" work/marble-halium/stock-verified/dtbo.img > "$t/led"
cmp "$t/led" "$d/factory-led.json"
python3 -B "$here/test-boot.py" "$d"
g="$root/work/marble-mainline/graphics-handoff-20261219"
python3 -B "$here/../graphics/verify.py" "$g" > "$t/graphics"
cmp "$t/graphics" "$g/verified.json"
python3 -B "$here/../graphics/test-repro.py" "$g" > "$t/graphics-v2"
cmp "$t/graphics-v2" "$g/reproducible.json"
for key in rescue heartbeat;do
 tool="$here/../$key"
 if [ "$key" = rescue ];then tool="$here/../kernel/rescue";fi
 dir="$root/work/marble-mainline/$key-20261219"
 python3 -B "$tool/verify.py" "$dir" > "$t/$key"
 cmp "$t/$key" "$dir/verified.json"
done
vol="$root/work/marble-mainline/usb-lab-20261219-rollback"
vol2="$root/work/marble-mainline/usb-lab-20261219-repeat4"
profiles="$root/work/marble-mainline/mtp-20261219"
python3 -B "$here/../kernel/rescue/verify-recovery.py" "$vol" test2 > "$t/vol"
cmp "$t/vol" "$vol/verified.json"
python3 -B "$here/../kernel/rescue/verify-recovery.py" "$vol" --repeat "$vol2" > "$t/again"
cmp "$t/again" "$vol/repeated.json"
python3 -B "$here/../mtp/verify.py" "$profiles" > "$t/profiles"
cmp "$t/profiles" "$profiles/verified.json"
python3 -B "$here/../mtp/combined.py" > "$t/phone"
cmp "$t/phone" "$profiles/combined4.sh"
w="$root/work/marble-mainline"
r="$here/.."
sleep_test="$w/sleep-20261219"
python3 -B "$r/kernel/sleep/timing.py" "$w/adaptation-rc1-20261218/ref/dsme-0.84.9/modules/iphb.c" > "$t/arithmetic"
cmp "$t/arithmetic" "$sleep_test/arithmetic.json"
while read -r tool evidence result;do
 python3 -B "$r/$tool" "$w/$evidence" >"$t/probe"
 cmp "$t/probe" "$w/$evidence/$result"
done <<'CHECK'
mtp/verify-boundary.py mtp-20261219 boundary.json
kernel/sleep/verify.py sleep-20261219 verified.json
kernel/sleep/verify-timing.py sleep-20261219 timing.json
kernel/sleep/verify-repeat.py sleep-20261219 repeat-202612190410.json
kernel/filesystems/verify.py filesystems-20261219 verified.json
quota/verify.py quota-20261219 verified.json
CHECK
bash "$here/replay-layout.sh"
python3 -B "$here/combined/verify.py" "$w/combined-20261219" >"$t/third"
cmp "$w/combined-20261219/verified.json" "$t/third"
python3 -B "$here/signatures/complete.py" "$w/signatures-20261219" >"$t/packages"
cmp "$w/signatures-20261219/complete.json" "$t/packages"
python3 -B "$here/standalone/inventory.py" "$w/standalone-20261219" >"$t/all-inputs"
cmp "$w/standalone-20261219/inventory.json" "$t/all-inputs"
python3 -B "$here/../kernel/power-abi/binary-diff.py" "$w/kernel-power-20261219/release-tree.tar" "$w/clean-kernel-20261219/direct/release-tree.tar" >"$t/modules"
cmp "$w/clean-kernel-20261219/direct/comparison.json" "$t/modules"
python3 -B "$here/check-matrix.py" "$d"
echo 'integration_replay=pass|phone_contact=0|release_accepted=0'
