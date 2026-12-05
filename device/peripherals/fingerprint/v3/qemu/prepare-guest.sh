#!/bin/bash
# From the Lima build directory, after build-fix.sh. The caller supplies the
# checksum-verified production delta, prior fix pack and a fresh guest directory.
set -eu -o pipefail
test "$#" = 3 && test -d "$1/payload" && test -d "$2/payload" && test ! -e "$3"
base=../build-fingerprint-v3-gkfix/root
ota=../build-modem-gnss-v2/ota
test -f "$base/v3pack/install-fingerprint-v3.sh"
mkdir -m 0700 "$3"
root=$3/root
cp -a --reflink=auto "$base" "$root"
v=src/device/peripherals/fingerprint/v3
install -d "$root/w9pack" "$root/w9prior"
cp -a "$1/." "$root/w9pack/"
cp -a "$2/"{install-fingerprint-v3-fix.sh,SHA256SUMS,payload} "$root/w9prior/"
install -m 0755 "$v/qemu/guest-checks" "$root/fp-checks"
install -m 0755 "$v/qemu/qsee-oracle" bin/{keymint-oracle,gk-oracle,wire-check,fpd-client} "$root/gkfix/"
lib=vendor/lib64/hw/fingerprint.goodix.default.so
install -m 0644 bin/fp-oracle.so "$root/gkfix/fingerprint.so"
install -m 0644 "$ota/$lib" "$root/mnt/marble-hal/$lib"
while read -r digest name; do
    if ! grep -Fxq "$digest  $name" "$1/payload/OTA-BASE-SHA256SUMS"; then
        case $name in vendor/bin/*) mode=0755 ;; *) mode=0644 ;; esac
        install -D -m "$mode" "$ota/$name" "$root/mnt/marble-hal/$name"
    fi
done <"$1/payload/OTA-SHA256SUMS"
awk -v f="$lib" '$2!=f' "$1/payload/OTA-SHA256SUMS" > "$root/v3lab/gkfix-list"
hash=$(sha256sum bin/fp-oracle.so)
printf '%s  %s\n' "${hash%% *}" "$lib" >>"$root/v3lab/gkfix-list"
sed -i '/^mknod \/dev\/qseecom/d' "$root/fp-mounts"
python3 "$v/seed-hal-properties.py" --qemu-listeners-ready "$ota/vendor/build.prop" \
    "$ota/system/system/build.prop" "$root/gkfix/control.properties"
python3 - >"$root/gkfix/log-canaries" <<'PY'
import hmac

seed = b"QEMU-KEYMINT-SEED!!!!!!!!!!!!!!!"
nonce = b"QEMU-KEYMINT-NONCE!!!!!!!!!!!!!!"
print("QEMU-KEYMINT-")
for value in (seed, nonce, hmac.digest(seed, nonce, "sha256"), hmac.digest(b"", nonce, "sha256")):
    print(value.hex())
    print(value.hex(" "))
PY
truncate -s 1900M "$3/guest.img"
mkfs.ext4 -q -F -d "$root" "$3/guest.img"
