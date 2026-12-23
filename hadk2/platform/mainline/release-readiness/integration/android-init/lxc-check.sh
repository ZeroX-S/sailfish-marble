#!/bin/sh
# Check the local LXC parser against a new stopped test name only.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
umask 077
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
w=$(mktemp -d /run/mbl-lxc-read.XXXXXXXX)
trap 'rm -rf -- "$w"' EXIT
id=$(basename "$w")
mkdir "$w/definitions"
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
echo "lxc.uts.name = $id" > "$w/safe"
echo 'lxc.this_key_does_not_exist = malformed' > "$w/invalid"
for probe in safe invalid;do
 rc=0
 /usr/libexec/marble-official/busybox timeout -k 1 4 taskset -c 0 nice -n 19 lxc-info -P "$w/definitions" -n "$id" --rcfile="$w/$probe" -s -H > "$w/result" 2>&1 ||rc=$?
 echo "parser=$probe|rc=$rc";head -6 "$w/result"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
