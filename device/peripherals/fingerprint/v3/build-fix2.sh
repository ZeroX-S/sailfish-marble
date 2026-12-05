#!/bin/bash
# Run from an isolated Lima build directory, with repository sources in src/.
# Arguments are the previous fix pack (closure pins) and a new output directory.
set -eu -o pipefail
test "$#" = 2 && test ! -e "$2"
src=src/device/peripherals/fingerprint/v3
ota=../build-modem-gnss-v2/ota
previous=$(realpath "$1")
(cd "$previous" && sha256sum -c SHA256SUMS)
(cd "$ota" && sha256sum -c "$previous/payload/OTA-SHA256SUMS")
bash "$src/build-fix.sh"
install -d "$2/payload"
install -m 0755 "$src/install-fingerprint-v3-fix2.sh" "$2/"
install -m 0755 bin/{fp-runtime,gatekeeper,gatekeeper-status,startup-log,servicemanager,keymint-init} "$2/payload/"
install -m 0755 "$src"/{run-hal,stop-trial} "$src/../v2/ssd-view" "$2/payload/"
install -m 0644 src/systemd/marble-fingerprint/marble-fp-hal.service "$2/payload/"
install -m 0644 "$previous/payload/"OTA-SHA256SUMS "$2/payload/OTA-BASE-SHA256SUMS"
install -m 0644 "$previous/payload/"FW-SHA256SUMS "$src/GK-PROBE-SHA256SUMS" "$2/payload/"
python3 "$src/keymint-closure.py" "$ota" "$2/payload/OTA-BASE-SHA256SUMS" >"$2/payload/OTA-SHA256SUMS"
ota_pins=$(realpath "$2/payload/OTA-SHA256SUMS")
(cd "$ota" && sha256sum -c "$ota_pins")
python3 "$src/seed-hal-properties.py" "$ota/vendor/build.prop" "$ota/system/system/build.prop" "$2/payload/hal.properties"
(cd "$2" && sha256sum install-fingerprint-v3-fix2.sh payload/* >SHA256SUMS && sha256sum -c SHA256SUMS)
