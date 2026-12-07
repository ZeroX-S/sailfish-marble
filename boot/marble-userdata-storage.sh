# Inserted in the userdata init after validation and before handing off to systemd.
# Stock PartitionManager promotes a lone System row to Mass, which stock About
# omits. Expose userdata once as User using a real bind mount of its home
# subtree. Keep the root's kernel source relative so PartitionManager's
# absolute-source filter skips it. Both mounts use the same ext4 superblock.
cd / || rescue userdata-relative-root-failed
bb mount -t ext4 -o rw,noatime "${device#/}" /sysroot || rescue userdata-ext4-rw-mount-failed
home_stage=/run/marble-home-mount
if ! [ -d /sysroot/home ] || [ -L /sysroot/home ] ||
        ! bb mkdir -m 0700 "$home_stage" ||
        ! bb mount -t ext4 -o rw,noatime "$device" "$home_stage"; then
    bb umount /sysroot || :
    rescue userdata-home-source-failed
fi
if ! bb mount -o bind "$home_stage/home" /sysroot/home; then
    bb umount "$home_stage" /sysroot || :
    rescue userdata-home-bind-failed
fi
if ! bb umount "$home_stage" || ! bb rmdir "$home_stage"; then
    bb umount /sysroot/home /sysroot || :
    rescue userdata-home-stage-cleanup-failed
fi
trace "marble_userdata_home=mounted|device=$device|same-ext4"
