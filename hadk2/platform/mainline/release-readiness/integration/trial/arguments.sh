#!/bin/sh
# No raw boot arguments, serial or firmware properties leave the phone.
set -eu
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
sha256sum /proc/cmdline /proc/device-tree/chosen/bootargs
for file in /proc/cmdline /proc/device-tree/chosen/bootargs;do
 tr '\000' '\n' <"$file"|awk -v path="$file" '{for(i=1;i<=NF;i++){n++;if($i ~ /^marble[.]hardware_policy(=|$)/)seen++;if ($i=="--")sep++}} END{print "source="path"|tokens="n"|policy="seen+0"|separator="sep+0}'
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
