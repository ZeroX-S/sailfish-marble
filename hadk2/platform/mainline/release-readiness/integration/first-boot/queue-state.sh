#!/bin/sh
# Compare script outputs and root task metadata without reading any user files.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
test -f /run/test/test-jobs.sh && [ "$(hostname)" = marble-build ]
[ ! -e /run/dbus ] && [ ! -e /proc/sys ] && [ ! -e /dev/block ]
echo "stamp=$1"
for name in /etc/dconf/db/vendor /etc/hostname /etc/fstab /etc/ssu/ssu.ini /etc/group /etc/passwd /usr/bin/timed /usr/sbin/mms-engine;do
 if [ -f "$name" ] && [ ! -L "$name" ];then
   h=$(sha256sum "$name"|cut -d' ' -f1)
   echo "state=$1|path=$name|hash=$h|meta=$(stat -c %u:%g:%a "$name")"
 else echo "state=$1|path=$name|absent";fi
done
if [ -L /media/sdcard ];then
 [ "$(readlink /media/sdcard)" = /run/media/defaultuser ]
 echo "state=$1|media=canonical"
else echo "state=$1|media=absent";fi
getcap /usr/bin/timed /usr/sbin/mms-engine |sort|sha256sum|awk -v s="$1" '{print "state="s"|caps="$1}'
find /etc/oneshot.d/0 -type l -print|sort|sha256sum|awk -v s="$1" '{print "state="s"|queue="$1}'
rpm -q --qf '%{VERSION}-%{RELEASE}|%{SHA1HEADER}\n' gpg-pubkey | sort|sha256sum|awk -v s="$1" '{print "state="s"|keys="$1}'
if [ -d /etc/zypp/repos.d ];then
 (cd /etc/zypp/repos.d;for f in *.repo;do
    [ ! -L "$f" ] && [ -f "$f" ] ||continue
    sha256sum "$f"
  done)|sort|sha256sum|awk -v s="$1" '{print "state="s"|repos="$1}'
fi
