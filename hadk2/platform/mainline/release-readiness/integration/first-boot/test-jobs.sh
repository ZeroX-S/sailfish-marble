#!/bin/sh
# Run the release's own queue in an inert, new OS tree. No host D-Bus,
# /sys, accounts, work directories, or network. Never launch timed or an app.
set -eu
umask 022
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset MIC_RUN SYSTEMD_OFFLINE USER GROUP
mode=$1
case "$mode" in original|candidate) ;;*)exit 13;;esac
cd /
bb=/usr/libexec/marble-official/busybox
[ "$(id -u)" = 0 ] && [ "$(hostname)" = marble-build ]
[ ! -e /run/marble-hardware ] && [ ! -e /run/dbus ] && [ ! -e /run/systemd/system ] &&
 [ ! -e /proc/sys ] && [ ! -e /dev/sda ] && [ ! -e /dev/dri ] && [ ! -e /dev/snd ] && [ ! -e /dev/input ] &&
 [ ! -e /dev/alarm ] && [ ! -e /dev/rtc0 ] && [ ! -e /dev/binder ] && [ ! -e /dev/video0 ] ||exit 14
grep -Eq '^CapBnd:[[:space:]]+00000000800400db$' /proc/self/status
grep -Eq '^NoNewPrivs:[[:space:]]+1$' /proc/self/status
[ -z "$(ls -A /sys)" ] && [ ! -e /home/defaultuser ] && [ ! -L /home/defaultuser ]
[ -z "$(pidof ssud ||:)" ] && [ -z "$(pidof timed ||:)" ] && [ -z "$(pidof systemd ||:)" ]
[ "$(cat /etc/marble-trial9|grep -c '^audio=11$')" = 1 ]
[ "$(cat /etc/sailfish-release|grep -c '^VERSION_ID=5.3.0.26$')" = 1 ]
check=/run/test/required.sha256
if [ "$mode" = candidate ];then check=/run/test/changed.sha256;fi
"$bb" sha256sum -s -c "$check" ||{ sha256sum -c "$check" |grep -v ': OK$';exit 17; }
echo "mode=$mode|system=offline|init=absent|live_users=0|interfaces=0|devices=4"
queue(){
 (cd /etc/oneshot.d;find 0 -type l -print|sort)
}
queue >/run/test/actual
cmp /run/test/actual /run/test/jobs ||{ echo 'wrong_queue';cat /run/test/actual;exit 19; }
while read -r k;do
 file=/etc/oneshot.d/$k
 [ "$(readlink "$file")" = "/usr/lib/oneshot.d/${k##*/}" ]
 [ -x "$file" ] && [ "$(stat -Lc %u:%g "$file")" = 0:0 ]
done < /run/test/jobs
[ -f /etc/oneshot.d/group.d/mtp ]
[ "$(ls -A /etc/oneshot.d/group.d)" = mtp ]
[ ! -e /media/sdcard ] && [ ! -L /media/sdcard ]
[ -z "$(getcap /usr/bin/timed)" ]
echo 'queue_verified=9|late=1|group=mtp'
# Copy no production identity, credentials or release state.
[ ! -s /etc/machine-id ] && [ ! -L /etc/machine-id ]
[ ! -f /etc/hostname ] || echo 'hostname_source=present'
echo "fstab=$(sha256sum /etc/fstab | cut -d' ' -f1)"
digest(){
 rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'|sort|sha256sum|cut -d' ' -f1
}
repo(){
 count=0
 for file in /etc/zypp/repos.d/*.repo;do
   [ -f "$file" ] && [ ! -L "$file" ] ||continue
   attr=$(awk -F= '/^enabled=/{e=$2} /^gpgcheck=/{g=$2} /^baseurl=/{s=($2~/^plugin:/?"plugin":"other")} END{print e":"g":"s}' "$file")
   echo "repo=$mode|attributes=$attr"
   count=$((count+1))
 done
 echo "repo_count=$mode|value=$count"
}
qrun(){
 stage=$1;shift
 rc=0
 "$bb" timeout -k 1 36 /usr/bin/oneshot "$@" >"/run/test/$stage.log" 2>&1 ||rc=$?
 log=/run/test/$stage.log
 echo "dispatch=$stage|status=$rc|reported=$(grep -c '^oneshot: ' "$log" ||:)|failed=$(grep -c ' - FAIL$' "$log" ||:)"
 [ "$rc" = 0 ] ||exit 21
 grep -E '^oneshot: /etc/oneshot.d/0/([a-z0-9-]+/)?[a-z0-9.-]+ - (OK|FAIL)$' "$log" |sed "s/^/event=$stage|/" ||:
 echo "observed=$stage|remaining=$(queue |wc -l)|bus_missing=$(grep -Eic 'failed to (connect|create bus)|not been booted|connection refused' "$log" ||:)|missing_media=$(grep -c 'sdcard.*No such file or directory' "$log" ||:)"
}
mountid=$(stat -c %d /)
[ "$mountid" = "$(stat -c %d /home)" ]
before=$(digest)
echo "database=$mode|before=$before"
echo "queue_inputs=$(sha256sum /run/test/actual|cut -c1-64)"
echo "hw_release=$([ -f /etc/hw-release ] && echo yes ||echo no)"
/usr/bin/ssu-sysinfo --pretty-name > /run/test/device-label 2>/run/test/info-error ||:
if grep -Fxq 'Redmi Note 12 Turbo' /run/test/device-label;then echo model=marble;else echo model=unknown;fi
if [ "$mode" = candidate ];then
 [ "$(cat /etc/hostname)" = marble ]
fi
/bin/sh /run/test/queue-state.sh before-jobs
qrun early
echo "group_queue=$(ls -A /etc/oneshot.d/group.d|wc -l)"
if [ "$mode" = candidate ];then
 /bin/sh /run/test/fixed-user.sh
else
 /bin/sh /run/test/stock-user.sh
fi
[ "$(id -u defaultuser)" = 100000 ]
id -G defaultuser |awk -v m="$(getent group mtp|cut -d: -f3)" '{for(i=1;i<=NF;i++)if($i==m)found++} END{print "bound_mtp="found+0}'
qrun late --late
repo
echo "cap_timed=$(getcap /usr/bin/timed)|cap_mms=$(getcap /usr/sbin/mms-engine)"
if [ -L /media/sdcard ];then echo "media_alias=$(readlink /media/sdcard)";else echo 'media_alias=absent';fi
echo "hostname_present=$([ -s /etc/hostname ] && echo 1 ||echo 0)"
echo "fstab_after=$(sha256sum /etc/fstab|cut -d' ' -f1)"
echo "trust_records=$(rpm -q gpg-pubkey|wc -l)"
echo "database=$mode|after=$(digest)"
/bin/sh /run/test/queue-state.sh after-jobs
queue |sed 's/^/pending=/'
[ "$(hostname)" = marble-build ] && [ ! -e /run/dbus ] && [ ! -e /run/systemd/system ]
[ -z "$(pidof ssud ||:)" ] && [ -z "$(pidof timed ||:)" ]
if [ "$mode" = original ];then
 /bin/sh /run/test/transition.sh --inspect
 /bin/sh /run/test/transition.sh --repair
 /bin/sh /run/test/transition.sh --inspect
 /bin/sh /run/test/transition.sh --restore
 /bin/sh /run/test/transition.sh --inspect
 [ "$(queue |wc -l)" = 2 ]
 echo 'repair_rehearsal=reverted'
fi
if [ "$mode" = candidate ];then
 /bin/sh /run/test/queue-state.sh before-repeat
 /bin/sh /run/test/fixed-user.sh
 qrun repeat
 qrun repeat-late --late
 /bin/sh /run/test/queue-state.sh after-repeat
 if [ -L /media/sdcard ] && [ ! -L /etc/oneshot.d/0/late/udisks2-symlink-mount-path ];then
     /bin/sh /run/test/negative.sh
 fi
fi
