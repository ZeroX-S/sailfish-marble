#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
mkdir root
zstd -dc "${1:-sailfish-marble-5.3.0.22-v2-rootfs.tar.zst}" |
    tar --acls --xattrs --xattrs-include='*' --numeric-owner --same-permissions -xf - -C root
bash prepare-qemu-usb.sh root
install -m 0644 marble-hal.{erofs,verity,manifest} root/usr/share/marble-hal/
install -D -m 0755 qemu-guest.sh root/usr/local/libexec/marble-qemu-guest
check=root/var/lib/marble-qemu-check
install -d -m 0755 "$check" root/etc/systemd/system/graphical.target.wants
install -m 0644 marble-packages.txt graphics.sha256 graphics-links.txt "$check/"
gcc -std=c11 -O2 -Wall -Wextra -Werror -static qemu-sandbox.c -o root/usr/bin/marble-qemu-sandbox
cat > root/usr/share/applications/marble-qemu-sandbox.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Marble QEMU sandbox check
Exec=/usr/bin/marble-qemu-sandbox

[X-Sailjail]
OrganizationName=org.marble
ApplicationName=marble-qemu-sandbox
EOF
cat > root/etc/systemd/system/marble-qemu-guest.service <<'EOF'
[Unit]
Description=Marble RPM rootfs guest evidence
DefaultDependencies=no
After=graphical.target marble-hal-mounts.service marble-camera-hal.socket marble-droidmedia-codec.socket policies-setup.service

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/marble-qemu-guest
StandardOutput=journal+console
StandardError=journal+console
TimeoutStartSec=180
EOF
ln -s ../marble-qemu-guest.service root/etc/systemd/system/graphical.target.wants/
truncate -s 4G root.ext4
mkfs.ext4 -q -F -O '^orphan_file,^metadata_csum_seed' -m 0 -L sailfish-root -d root root.ext4
e2fsck -fn root.ext4
debugfs -R 'ea_list /usr/bin/timed' root.ext4
truncate -s 33G marble-qemu.raw
sgdisk --clear \
    --new=1:2048:+8M --change-name=1:modem_a \
    --new=2:0:+8M --change-name=2:bluetooth_a \
    --new=3:0:+8M --change-name=3:dsp_a \
    --new=7:0:+32G --change-name=7:userdata marble-qemu.raw
for tuple in 1:modem_a.vfat 2:bluetooth_a.vfat 3:dsp_a.ext4 7:root.ext4; do
    part=${tuple%:*}
    first=$(sgdisk -i "$part" marble-qemu.raw | awk '/First sector:/ {print $3}')
    # The sparse destination is initially zero, so sparse writes are safe.
    dd if="${tuple#*:}" of=marble-qemu.raw bs=1M oflag=seek_bytes seek="$((first * 512))" conv=notrunc,sparse status=none
done
sgdisk -p marble-qemu.raw
