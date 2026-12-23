#!/bin/sh
# No mounts, modules, network, user directories or block operations.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
zcat /proc/config.gz | grep -E '^(# )?CONFIG_(BTRFS_FS|F2FS_FS|UDF_FS|NFS_FS|NFS_V4|CIFS|NTFS3_FS|VFAT_FS|EXFAT_FS|EXT4_FS|CUSE|FUSE_FS|AUTOFS_FS)(=| is not set)' |sort
awk '$NF~/^(btrfs|f2fs|nfs|nfs4|cifs|smb3|exfat|udf|ntfs3|vfat|ext4|autofs|fuse)$/{print "registered="$NF}' /proc/filesystems|sort
for n in udf exfat ntfs3 cifs cuse fuse;do
 file=$(find "/lib/modules/$(uname -r)/kernel/fs" -name "$n.ko" -type f -print -quit)
 if [ -n "$file" ];then
   echo "available=$n|sha=$(sha256sum "$file"|cut -c1-64)"
 else echo "not_found=$n";fi
done
for p in / /home;do
 d=$(awk -v p="$p" '$5==p{print $3}' /proc/self/mountinfo)
 [ -r "/sys/dev/block/$d/dm/name" ]
 echo "mount=$p|dm=$(cat "/sys/dev/block/$d/dm/name")|slave=$(ls "/sys/dev/block/$d/slaves")|filesystem=$(findmnt -rn -o FSTYPE --target "$p")"
done
echo "system_failed=$(systemctl --failed --no-legend|wc -l)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
