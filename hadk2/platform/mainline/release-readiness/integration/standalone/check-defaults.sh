#!/bin/sh
# No account data, journal contents, network use or verification scripts.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "kernel=$(uname -r)"
rpm -q shadow-utils user-managerd sailjail-permissions adaptation-marble-halium-cover-alpha libcap mms-engine timed-qt5
for p in /etc/login.defs /etc/sailjail/permissions/Base.permission /usr/sbin/mms-engine /usr/bin/timed /usr/lib/oneshot.d/setcaps-timed.sh /usr/libexec/marble-cover-alpha/sailjail-base;do
 [ -f "$p" ] && [ ! -L "$p" ] || exit 1
 sha256sum "$p"
done
for p in /usr/sbin/mms-engine /usr/bin/timed;do
 if caps=$(/usr/sbin/getcap -n "$p");then
  echo "getcap=$p|value=${caps:-empty}"
 else echo "getcap=$p|status=failed";fi
done
for p in /var/log/journal /etc/ssu/ssu.ini /usr/sbin/mms-engine /usr/bin/timed;do
 [ -d "$p" ] || [ -f "$p" ] || continue
 stat -c 'metadata=%n|mode=%a|uid=%u|gid=%g' "$p"
done
echo "timed_oneshot=$(if [ -e /etc/oneshot.d/0/setcaps-timed.sh ];then echo pending;else echo absent;fi)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$boot" = "$(cat /proc/sys/kernel/random/boot_id)" ]
