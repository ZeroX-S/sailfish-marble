#!/bin/sh
# This runs inside a disposable chroot with no systemd, /sys, user data,
# partition nodes, mounted phone filesystems, audio devices or network.
set -eu
bb(){ /bin/busybox "$@"; }
. /hooks
. /charge
umask 077
[ ! -e /sys ] && [ ! -e /dev/block ] && [ ! -e /run/systemd ] && [ ! -e /proc/1 ]
[ ! -e /usr ] && [ ! -e /home ] && [ ! -e /var ]
bb sh -n /init.preview
echo "lab=initrd-tools|pid1_invoked=0|mode=$1"
dir=/run/marble-early-log
unit=marble-early-log.service
target=/run/systemd/system
case "$1" in
 user|charge)
    marble_log_head
    [ -s "$dir/begin" ]
    if marble_log_head;then exit 15;fi
    echo 'refuse=duplicate-begin'
    if [ "$1" = charge ];then
        [ "$(marble_boot_target 'rdinit=/init androidboot.mode=charger')" = actdead.target ]
        marble_charge_setup /run
    else
        [ "$(marble_boot_target 'rdinit=/init')" = default ]
    fi
    marble_log_handoff
    bb cmp "$target/$unit" /unit
    [ "$(bb readlink "$target/sysinit.target.wants/$unit")" = "../$unit" ]
    [ "$(bb stat -c %a "$dir")" = 700 ]
    [ "$(bb stat -c %a "$dir/reader")" = 700 ]
    [ "$(bb stat -c %a "$target/$unit")" = 600 ]
    # The unit manager is deliberately absent. Run exactly its reader command
    # after the deadline on this late boot. This cannot establish early coverage.
    "$dir/reader" follow > "$dir/follow"
    for stage in begin switch follow;do
        [ "$(bb stat -c %u:%g:%a "$dir/$stage")" = 0:0:600 ]
        [ "$(bb wc -l < "$dir/$stage")" -eq 1 ]
        bb cat "$dir/$stage"
    done
    if marble_log_handoff;then exit 16;fi
    echo 'refuse=duplicate-switch'
    n=0
    for key in sshd.socket sshd.service sshd@.service sshd-keys.service runlevel-user-done.service;do
        if [ "$1" = charge ];then
            [ "$(bb readlink "$target/$key")" = /dev/null ]
            n=$((n+1))
        else
            [ ! -e "$target/$key" ] && [ ! -L "$target/$key" ]
        fi
    done
    echo "handoff=$1|masks=$n|unit=exact|reader=manual-only|raw_text=0"
    ;;
 unavailable)
    if marble_log_head;then exit 17;fi
    if marble_log_handoff;then exit 18;fi
    [ ! -e "$dir/begin" ] && [ ! -e "$target/$unit" ]
    echo "refuse=$1|boot_continues=1"
    ;;
 conflict|link|stale|archive)
    marble_log_head
    case "$1" in
        conflict) bb mkdir -p "$target";echo retained > "$target/$unit" ;;
        link) bb mkdir /foreign;bb ln -s /foreign /run/systemd ;;
        stale) bb mkdir -p "$target/sysinit.target.wants";bb ln -s ../existing "$target/sysinit.target.wants/$unit" ;;
        archive) bb mkdir -p /sysroot/etc/systemd/system;echo older >/sysroot/etc/systemd/system/"$unit" ;;
    esac
    if marble_log_handoff;then exit 19;fi
    case "$1" in
        conflict) [ "$(bb cat "$target/$unit")" = retained ];;
        link) [ ! -e /foreign/system ];;
        stale) [ "$(bb readlink "$target/sysinit.target.wants/$unit")" = ../existing ];;
        archive) [ "$(bb cat /sysroot/etc/systemd/system/"$unit")" = older ];;
    esac
    [ ! -e "$dir/switch" ]
    echo "refuse=$1|boot_continues=1"
    ;;
 *)exit 20;;
esac
