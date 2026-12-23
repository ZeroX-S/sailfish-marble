#!/bin/bash
# Offline, serial. No SSH, AVB tool, loader, incoming downloads, mounts or trial boot.
set -euo pipefail
umask 077
export LC_ALL=C OMP_NUM_THREADS=1 ZSTD_NBTHREADS=1 MAKEFLAGS=-j1
src=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "$src/../../../../../../../.." && pwd -P)
cd "$repo"
case "$#" in 0) scope=small;;1) scope=$1;[ "$scope" = --full ] ||exit 8;;*)exit 9;;esac
d=$repo/work/marble-mainline/halium-loops-20261219
[ -f "$d/first-image.json" ] && [ ! -L "$d" ]
out=$(mktemp -d "$d/.checks.XXXXXXXX")
trap 'rm -f "$out/receipt";rmdir "$out"' EXIT
verify(){
 local source=$1 filename=$2
 shift 2
 nice -n 19 python3 -B "$src/$source" "$@" >"$out/receipt"
 cmp "$d/$filename" "$out/receipt"
 printf 'matched=%s\n' "$filename"
}
verify proof.py proof.json "$d"
verify policy10.py inputs10.json "$d"
verify verify10.py runtime10.json "$d"
verify verify-rpm.py transaction.json "$d"
verify gate10.py trial-witness10.sh --emit "$d"
verify gate10.py gate10.json --check "$d"
verify verify-full.py clean10.json "$d" case2
verify first10.py first10.json --check "$d"
verify verify-full.py jobs10.json "$d" --first case3
verify verify-full.py switch10.json "$d" --switch case4
verify first-gate.py first-gate.json "$d" --check
verify report.py summary.json "$d"
verify donor-verify.py donor.json "$d"
verify distribution.py release10/report.json "$d" --check
verify delivery-check.py delivery.json "$d" --check
verify root/receipt.py root-session/reconciled.json "$d" --check
verify root/filesystem.py root-session/restored.json "$d"
verify ../../../../adreno/verify.py ../adreno-20261220/metrics.json "$d/../adreno-20261220"
verify ../../../../idle/current/verify.py ../idle-20261220/verified.json "$d/../idle-20261220"
verify ../../../../light/current/verify.py ../backlight-20261220/verified.json "$d/../backlight-20261220"
verify ../../../../light/current/wake.py ../backlight-20261220/wake-controls.json "$d/../backlight-20261220"
verify ../../../../bluetooth/discovery/verify.py ../bluetooth-20261220/verified.json "$d/../bluetooth-20261220"
verify ../../../../wifi-control/tunnel/verify.py ../tunnel-20261220/verified.json "$d/../tunnel-20261220"
verify ../../trial/board/check.py ../hadk2-fit-refresh-20261220/retained-check.json "$d/../hadk2-fit-refresh-20261220" --retained
verify ../policy-candidate/verify-package.py ../android-init-20261219/recovery/verified.json
verify ../../../../wifi-control/tunnel/daemon/evidence.py ../connmand-20261220/verified.json "$d/../connmand-20261220"
verify ../../../../http1-compat/session/evidence.py ../http-session-20261220/verified.json "$d/../http-session-20261220"
verify ../../boot-recheck/evidence.py ../boot-recheck-20261220/verified.json "$d/../boot-recheck-20261220"
verify ../../../../pinyin-compat/keyboards/verify.py ../keyboards-20261220/verified.json "$d/../keyboards-20261220"
if [ "$scope" = --full ];then
 verify ../../../../pinyin-compat/keyboards/verify.py ../keyboards-20261220/verified.json "$d/../keyboards-20261220" --full
 verify images.py images.json "$d"
 verify recreate.py reverse10.json "$d" storage
 verify recreate.py first-image.json "$d" first
 verify donor-readback.py donor/readback.json "$d"
 for part in odm system vendor;do
  verify ext4-restore.py "ext4-$part.json" "$d" "$part"
 done
 verify delivery-check.py delivery-full.json "$d" --full
 verify root/verify_tree.py root-session/verified1.json "$d" root1
fi
nice -n 19 python3 -B "$src/../../check-matrix.py" "$d/../integration-20261219"
printf 'v10_evidence=verified|scope=%s|device_retested=0|physical_boot=0|release_approved=0\n' "$scope"
