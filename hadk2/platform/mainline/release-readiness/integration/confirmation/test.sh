#!/bin/sh
# File-level replay only. The two packages supply just the unit and link.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
cd /trial
[ "$(id -u)" = 0 ]
[ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/systemd ] && [ ! -e /proc/1 ]
[ ! -e /usr/libexec/marble-official/ab ] && [ ! -e /dev/block ] && [ ! -e /run/dbus ]
echo 'view=private|sysfs=0|block_devices=0|proc=0|slot_program=0|manager=0'
unit=marble-ab-mark-successful.service
root=/trial/isolated-view
dir=$root/etc/systemd/system
drop=$dir/$unit.d
hold=$drop/99-offline-trial.conf
want=$dir/graphical.target.wants/$unit
expect(){
    rc=0
    sh protect.sh "$root" "$2" > refusal 2>&1 ||rc=$?
    [ "$rc" = 42 ] && grep -Fxq "hold_refused=$1" refusal || { cat refusal; exit 27; }
    echo "negative=$1"
}
load_unit(){
    [ ! -L "$dir/$unit" ]
    cp "$1.service" "$dir/$unit"
    chmod 644 "$dir/$unit"
    if [ ! -L "$want" ];then ln -s "../$unit" "$want";fi
    echo "file_replay=$1"
}
test_hold(){
    sh protect.sh "$root" --verify
    cmp "$hold" original.conf
    ./condition < "$hold"
    [ "$(readlink "$want")" = "../$unit" ]
}
printf '[Unit]\nConditionPathExists=/\n' | ./condition
./condition < original.conf
for scenario in upgrade fresh;do
    echo "begin=$scenario"
    mkdir -p "$dir/graphical.target.wants"
    if [ "$scenario" = upgrade ];then load_unit old;else load_unit new;fi
    expect missing --verify
    sh protect.sh "$root" --stage
    test_hold
    id=$(stat -c %d:%i "$hold")
    sh protect.sh "$root" --stage
    [ "$(stat -c %d:%i "$hold")" = "$id" ]
    if [ "$scenario" = upgrade ];then
        load_unit new
        test_hold
    fi
    cp original.conf "$drop/zz-override.conf"
    expect override --verify
    rm "$drop/zz-override.conf"
    printf '[Unit]\nConditionPathExists=/\n' > "$hold"
    expect content --stage
    printf '[Unit]\nConditionPathExists=/\n' |cmp - "$hold"
    cp original.conf "$hold"
    chmod 600 "$hold"
    expect unexpected --verify
    chmod 644 "$hold"
    ln "$hold" duplicate
    expect unexpected --verify
    rm duplicate
    mv "$hold" saved
    ln -s /trial/saved "$hold"
    expect unexpected --stage
    [ "$(readlink "$hold")" = /trial/saved ]
    rm "$hold"
    mv saved "$hold"
    mv "$drop" moved
    ln -s /trial/moved "$drop"
    expect dropin --stage
    rm "$drop"
    mv moved "$drop"
    printf '\n' >> "$dir/$unit"
    expect digest --verify
    cp new.service "$dir/$unit"
    rm "$want"
    expect link --stage
    ln -s "../$unit" "$want"
    mkdir -p "$root/run/systemd"
    expect active --stage
    rmdir "$root/run/systemd" "$root/run"
    if [ "$scenario" = upgrade ];then load_unit old;fi
    test_hold
    [ "$(stat -c %d:%i "$hold")" = "$id" ]
    # Remove only the exact test-owned hold on an empty throwaway fixture,
    # after checking the original files and excluding all active trees.
    [ ! -e "$root/usr" ] && [ ! -e "$root/dev" ] && [ ! -e "$root/proc" ]
    cmp original.conf "$hold"
    rm "$hold"
    rmdir "$drop"
    cmp old.service "$dir/$unit"
    expect missing --verify
    rm "$dir/$unit" "$want"
    rmdir "$dir/graphical.target.wants" "$dir" "$root/etc/systemd" "$root/etc" "$root"
    echo "restored=$scenario|trial_files=0|service_runs=0|slot_program=absent"
done
