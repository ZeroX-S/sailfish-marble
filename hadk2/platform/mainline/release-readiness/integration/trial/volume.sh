#!/bin/sh
# No partition is opened here. The device-mapper name may resolve to a
# symlink or a second block node. Match its major/minor against sysfs.
trial_geometry() (
    [ "$(bb cat /sys/class/block/sda33/size)" = 470183896 ] &&
        [ "$(bb cat /sys/class/block/sda33/start)" = 24858624 ] &&
        [ "$(bb cat /sys/block/sda/queue/logical_block_size)" = 4096 ] &&
        bb grep -Fxq PARTNAME=userdata /sys/class/block/sda33/uevent
)
trial_volumes() (
    total=0
    for node in /sys/block/dm-*;do
        [ -e "$node/slaves/sda33" ] || continue
        [ "$(bb ls -1 "$node/slaves")" = sda33 ] || exit 1
        name=$(bb cat "$node/dm/name") || exit 2
        case "$name:$(bb cat "$node/size")" in
            sailfish-root:25165824|sailfish-home:445014016) ;;
            *) exit 3 ;;
        esac
        lv=/dev/mapper/$name
        [ -b "$lv" ] || exit 4
        dev=$(bb cat "$node/dev") || exit 5
        id=$(printf '%x:%x' "${dev%:*}" "${dev#*:}") || exit 6
        [ "$(bb stat -Lc %t:%T "$lv")" = "$id" ] || exit 7
        total=$((total+1))
    done
    [ "$total" = 2 ] && [ -b /dev/mapper/sailfish-root ] && [ -b /dev/mapper/sailfish-home ]
)
