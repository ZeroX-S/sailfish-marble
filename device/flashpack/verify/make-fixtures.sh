#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
export LC_ALL=C
cd "${1:?fixture workspace required}"
out=$PWD/out
mkdir -p "$out"/{hal,firmware} root/{bin,dev,etc/systemd/system/sysinit.target.wants,proc,run,sys,usr/lib/systemd,usr/local/libexec,usr/share,var/lib} hal/{system,vendor,system_ext}
install -m 0755 /bin/busybox root/bin/busybox
ln -s busybox root/bin/sh
ln -s busybox root/bin/grep
ln -s ../../../bin/busybox root/usr/local/libexec/marble-usb-ecm-setup
ln -s ../../../bin/busybox root/usr/local/libexec/run-as-sailfish
touch root/etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
printf '%s\n' ID=sailfishos VERSION_ID=5.3.0.22 > root/etc/sailfish-release
install -m 0755 boot-witness.sh root/usr/lib/systemd/systemd
printf 'Marble HVF metadata witness\n' > root/usr/share/identity
ln root/usr/share/identity root/usr/share/hardlink
ln -s identity root/usr/share/symlink
cp /bin/busybox root/usr/share/capillary
sudo -n chown -hR 0:0 root
sudo -n python3 - <<'PY'
import os
import struct
p = "root/usr/share/identity"
os.chown(p, 100000, 100001)
os.chmod(p, 0o640)
os.setxattr(p, "user.marble.test", b"marble-xattr")
entries = [(1, 6, -1), (2, 4, 100002), (4, 0, -1), (16, 4, -1), (32, 0, -1)]
acl = struct.pack("<I", 2) + b"".join(struct.pack("<HHi", *row) for row in entries)
os.setxattr(p, "system.posix_acl_access", acl)
PY
sudo -n setcap cap_net_raw+ep root/usr/share/capillary
sudo -n tar -C root --format=pax --sort=name --mtime='@0' --numeric-owner \
    --pax-option=delete=atime,delete=ctime --acls --xattrs --xattrs-include='*' \
    -cf - . | zstd -q -T1 -3 -o "$out/rootfs.tar.zst"

for name in system vendor system_ext; do
    printf 'Stage 3A HAL fixture %s\n' "$name" > "hal/$name/witness"
done
python3 - <<'PY'
from pathlib import Path
Path("hal/system/hash-witness").write_bytes(bytes(range(256)) * 4000)
PY
data=$out/hal/marble-hal.erofs
tree=$out/hal/marble-hal.verity
mkfs.erofs -b4096 -T0 -U 1096ef26-443e-5afa-a4e2-c59bc4bb11e9 --all-root "$data" hal >&2
salt=d79b01f2f7ac2e153b8073cf60037f4f1084534354f79357b291167affb180b0
blocks=$(( $(stat -c %s "$data") / 4096 ))
verity=(--format=1 --no-superblock --data-block-size=4096 --hash-block-size=4096
        --data-blocks="$blocks" --hash=sha256 --salt="$salt")
veritysetup format "${verity[@]}" "$data" "$tree" > "$out/verity-format.txt"
root_hash=$(awk '/^Root hash:/ {print $3}' "$out/verity-format.txt")
veritysetup verify "${verity[@]}" "$data" "$tree" "$root_hash"
cat > "$out/hal/marble-hal.manifest" <<MANIFEST
FORMAT_VERSION=1
FSTYPE=erofs
DATA_BLOCK_SIZE=4096
HASH_BLOCK_SIZE=4096
DATA_BLOCKS=$blocks
DATA_SECTORS=$((blocks * 8))
HASH_ALG=sha256
ROOT_HASH=$root_hash
SALT=$salt
EROFS_SHA256=$(sha256sum "$data" | awk '{print $1}')
VERITY_SHA256=$(sha256sum "$tree" | awk '{print $1}')
SOURCE_PROFILE=lineage-22.2-20251007-marble
MANIFEST
for name in bluetooth dsp dtbo modem vbmeta vendor_boot; do
    printf 'Stage 3A synthetic %s firmware (odd sized)\n' "$name" > "$out/firmware/$name.img"
done
gcc -static -Os -s -Wall -Wextra -Werror metadata-witness.c -o "$out/metadata-witness"
