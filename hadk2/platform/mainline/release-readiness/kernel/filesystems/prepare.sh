#!/bin/bash
export COPYFILE_DISABLE=1
# Create only new regular files in a disposable build directory. No devices.
set -euo pipefail
umask 077
export LC_ALL=C
[[ "$(pwd -P)" = /var/tmp/marble-kabi.*/fs-lab ]]
mkdir -p downloads tools
cd downloads
apt-get --print-uris download f2fs-tools=1.16.0-1 udftools=2.3-1build2 exfatprogs=1.2.2-1build1 > plan
[ "$(wc -l <plan)" -eq 3 ]
while read -r url file size sum;do
 [[ "$url" = "'http://ports.ubuntu.com/ubuntu-ports/pool/"* && "$file" =~ ^[A-Za-z0-9._-]+_arm64.deb$ ]]
 url=${url//\'/};url=${url/http:/https:}
 [ -f "$file" ] || curl --retry 2 -fsSL --max-time 45 "$url" -o "$file"
 echo "${sum#SHA512:}  $file"|sha512sum -c -
 dpkg-deb -x "$file" ../tools
done < plan
cd ..
export PATH=$PWD/tools/usr/sbin:$PWD/tools/sbin:/usr/sbin:$PATH
mkdir media
cd media
for fs in btrfs f2fs udf exfat ntfs3 vfat ext4;do
 f="$fs.raw"
 [ ! -e "$f" ] && [ ! -L "$f" ]
 truncate -s 256M "$f"
 [ -f "$f" ] && [ ! -b "$f" ]
 case "$fs" in
 btrfs) mkfs.btrfs -q -f -L MARBLE "$f";;
 f2fs) mkfs.f2fs -q -f -l MARBLE "$f";;
 udf) mkudffs --media-type=hd --blocksize=512 --label=MARBLE "$f";;
 exfat) mkfs.exfat -L MARBLE "$f";;
 ntfs3) mkntfs -Q -F -s 512 -L MARBLE "$f";;
 vfat) mkfs.vfat -F 32 -n MARBLE "$f";;
 ext4) mkfs.ext4 -q -F -L MARBLE "$f";;
 esac
 blkid -p -s TYPE -o value "$f"
done
sha256sum *.raw >SHA256SUMS
cat SHA256SUMS
tar --exclude='._*' --exclude='.DS_Store' -czSf ../media.tar.gz *.raw SHA256SUMS
