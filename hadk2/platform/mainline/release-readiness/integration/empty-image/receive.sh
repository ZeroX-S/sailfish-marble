#!/bin/sh
# Store package files only in an ephemeral, private tmpfs input cache.
set -eu
for n in /run/mbl-clean9.*;do [ ! -e "$n" ] && [ ! -L "$n" ] ||exit 14;done
d=$(mktemp -d /run/mbl-clean9.XXXXXXXX)
case "$d" in /run/mbl-clean9.????????) ;;*)exit 15;;esac
keep=0
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 if [ "$keep" != 1 ];then rm -rf -- "$d";fi
 echo "result=$rc|cache=$keep"
 exit "$rc"
}
trap finish EXIT
trap 'exit 93' HUP INT TERM
echo "input=${d##*/}"
cd "$d"
[ "$(stat -c %u:%g:%a .)" = 0:0:700 ] && [ "$(findmnt -nr -o FSTYPE --target .)" = tmpfs ]
"$bb" timeout -k 4 940 taskset -c 0 nice -n 19 tar -xf -
echo 'PIN_INPUT  inputs.sha256' |sha256sum -c -
[ "$(find . -type f|wc -l)" = 801 ] && [ -z "$(find . ! -type d ! -type f -print -quit)" ]
[ "$(find data -name '*.rpm' -type f|wc -l)" = 795 ]
"$bb" timeout -k 1 8 taskset -c 0 nice -n 19 "$bb" sha256sum -s -c inputs.sha256
"$bb" timeout -k 2 100 taskset -c 0 nice -n 19 "$bb" sha256sum -s -c SHA256SUMS
[ "$(stat -c %u:%g:%a .)" = 0:0:700 ]
after=$(live_state);echo "$after"
[ "$before" = "$after" ]
echo "files=795|input_sha=PIN_INPUT|used_kib=$(du -sk .|cut -f1)|available=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
keep=1
