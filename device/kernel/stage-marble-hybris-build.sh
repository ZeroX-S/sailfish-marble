#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
tree=$(realpath "$1")
[[ -d "$tree/.repo/manifests.git" ]]
[[ $(git -C "$tree/.repo/manifests" rev-parse HEAD) == 4a43daf7abbd3913efb45b8b8772f8549d074f25 ]]
[[ $(git -C "$tree/device/xiaomi/marble" rev-parse HEAD) == 26084bb24e12977140921aa02dbd29eb2432ba6d ]]
[[ $(git -C "$tree/kernel/xiaomi/sm8450" rev-parse HEAD) == 992742f9cdcc5ba27e07464a5b2c6a8474ffd1f0 ]]
[[ $(git -C "$tree/hybris/hybris-boot" rev-parse HEAD) == f0d723b685faef56df0c864e97ce2774b066c89c ]]

cd "$tree"
install -m 0644 "$platform/kernel-early-boot.fragment" kernel/xiaomi/sm8450/arch/arm64/configs/vendor/marble-hybris.config
install -m 0644 "$platform/marble-physical-partitions.tsv" hybris/hybris-boot/marble-physical-partitions.tsv
install -m 0755 "$platform/marble-fixup-mountpoints.py" hybris/hybris-boot/marble-fixup-mountpoints.py

python3 - <<'PY'
from pathlib import Path

board = Path('device/xiaomi/marble/BoardConfig.mk')
include = 'include device/xiaomi/sm8450-common/BoardConfigCommon.mk\n'
config = 'TARGET_KERNEL_CONFIG += vendor/marble-hybris.config\n'
text = board.read_text()
if config not in text:
    if text.count(include) != 1:
        raise SystemExit('Unexpected marble BoardConfig; cannot attach the Hybris kernel config')
    board.write_text(text.replace(include, include + '\n' + config))

mountpoints = Path('hybris/hybris-boot/fixup-mountpoints')
fallback = '    *)\n        cat <<EOF\n'
entry = '    "marble")\n        exec "$(dirname "$0")/marble-fixup-mountpoints.py" "$@"\n        ;;\n'
text = mountpoints.read_text()
if entry not in text:
    if text.count(fallback) != 1:
        raise SystemExit('Unexpected Hybris mountpoint dispatcher')
    mountpoints.write_text(text.replace(fallback, entry + fallback))
PY

printf '%s\n' 'marble_hybris_board=ready|kernel_fragment=marble-hybris.config|mountpoint_map=physical-ab'
