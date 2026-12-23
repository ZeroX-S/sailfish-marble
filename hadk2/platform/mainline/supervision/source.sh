#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
f=/usr/share/marble-halium/vibrator/phone-vibrator-probe.sh
[ "$(rpm -qf --qf '%{SHA1HEADER}' "$f")" = 06d0f6257c29065a6c61c29709b66a0595f61a5f ]
[ "$(sha256sum "$f"|cut -c1-64)" = d941ce45c24ab6fc8e8eec737e6effcb5662b86f08e9929e24f82bf34342d21d ]
cat "$f"
