#!/bin/busybox sh
# Only the LXC fixture's init. The Android tree is data, never a command.
set -eu
export PATH=/bin LC_ALL=C
umask 077
cd /
exec >/evidence/status 2>&1
echo "probe=started|pid=$$"
[ "$$" = 1 ]
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/1/status
grep -Eq '^CapBnd:[[:space:]]+0+$' /proc/1/status
grep -Eq '^NoNewPrivs:[[:space:]]+1$' /proc/1/status
[ "$(readlink /proc/1/exe)" = /bin/busybox ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ ! -e /init ] && [ ! -e /system/bin/init ] && [ ! -e /system/bin/bootctl ] && [ ! -e /system/bin/sh ]
[ ! -e /sys/class ] && [ ! -e /run/dbus ] && [ ! -e /home ] && [ ! -e /data/misc ]
[ ! -e /dev/socket ] && [ -z "$(find /dev -type c -o -type b)" ]
echo "bounds=private|caps=0|nnp=1|devices=0|network=lo|android_init=absent"
for ns in mnt pid ipc uts net;do echo "guest_ns=$ns|$(readlink /proc/self/ns/$ns)";done
echo "manifest=$(sha256sum /candidate.sha256|cut -d' ' -f1)"
sha256sum -s -c /candidate.sha256
n=0
while read -r h p;do
 [ -f "/$p" ] && [ ! -L "/$p" ]
 attrs=$(stat -c '%u:%g:%a' "/$p")
 case "$p" in
 system/bin/on-post-data.sh) [ "$attrs" = 0:2000:755 ];;
 *) [ "$attrs" = 0:0:644 ];;
 esac
 awk -v p="/$p" '$5==p {if($6 !~ /(^|,)ro(,|$)/) bad=1; n++} END{exit bad||n!=1}' /proc/1/mountinfo
 n=$((n+1))
 echo "seen=$n|file=$p|state=ro|owner=$attrs|device_inode=$(stat -c %d:%i "/$p")"
done < /candidate.sha256
[ "$n" = 41 ]
# Read the resulting declarations. Never execute donor commands.
if grep -Eq '^[[:space:]]*bootctl([[:space:]]|$)' system/bin/on-post-data.sh;then exit 41;fi
if grep -Eq '^[[:space:]]*service ' vendor/etc/init/android.hardware.boot@1.2-service.rc;then exit 42;fi
if grep -Eq '^[[:space:]]*start vendor[.]ipacm' vendor/etc/init/ipacm.rc;then exit 43;fi
grep -Fxq '    disabled' vendor/etc/init/ipacm.rc
health=vendor/etc/init/android.hardware.health@2.1-service.rc
grep -Fxq '    interface android.hardware.health@2.1::IHealth default' "$health"
grep -Fxq '    interface android.hardware.health@2.0::IHealth default' "$health"
grep -Fxq '    user system' "$health"
grep -Fxq '    disabled' "$health"
grep -Fxq '    oneshot' "$health"
echo 'effective=verified|files=41|boot_service=0|bootctl_request=0|ipa_auto=0|health_interfaces=2|commands_executed=0'
echo 'probe=finished'
