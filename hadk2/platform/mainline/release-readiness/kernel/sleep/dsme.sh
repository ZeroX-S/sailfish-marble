#!/bin/sh
# Only the QEMU lab root may request suspend. Never use this on a handset.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
grep -qw 'marble_sleep_virt=1' /proc/cmdline
[ "$(cat /sys/block/vda/serial)" = marble-sleep-lab ]
[ "$(cat /sys/class/rtc/rtc0/name)" = 'rtc-pl031 9010000.pl031' ]
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/sda ] && [ ! -e /dev/block ] ||exit 10
[ "$(cat /sys/power/mem_sleep)" = '[s2idle]' ]
[ "$(cat /sys/power/autosleep)" = off ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo 'e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
c746d94d90b0b307e354dbad410f1e6330ab2809f0f45dd416a0145d6547e48c  /usr/lib64/libiphb.so.0.0.0
bcb3ca06bf5a9b6077f15abcf368a331571d2d0bc7b31b7ca38706d8a694bc67  /run/listener' |sha256sum -c -
variant=official
if [ -f /run/transaction ];then
 /bin/sh /run/transaction upgrade
 variant=rpm
fi
if [ -f /run/variant ];then
 variant=$(cat /run/variant)
 case "$variant" in
  earlier) hash=711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f;;
  reference) hash=c2caaea677a8a3fbcd7523d3d288662123c0fe224a46eca7aac620ee69b2438b;;
  protected) hash=1bf05419696b66316aceee85a2e087b0a1d8e50f7ad09e78d05397b0ac793237;;
  *)exit 51;;
 esac
 echo "$hash  /run/iphb.so"|sha256sum -c -
 # The module overlay lives only in the verified Linux virt RAM root.
 [ "$(awk '$5=="/" {for(i=1;i<=NF;i++)if($i=="-")print $(i+1)}' /proc/self/mountinfo)" = overlay ] || exit 52
 cp /run/iphb.so /usr/lib64/dsme/iphb.so
 echo "$hash  /usr/lib64/dsme/iphb.so"|sha256sum -c -
fi
echo "variant=$variant"
mkdir -p /run/dbus /run/dsme /var/lib/dsme /var/lib/dbus
cat >/run/bus.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
bb=/usr/libexec/marble-official/busybox
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
dbus-daemon --config-file=/run/bus.conf --fork --nopidfile
if [ "$1" = paired ];then
 echo '0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce
fd6c3203f388cc13f2e13b719de5bfd3972e3e330f8960bf84336676f877cb20  /usr/lib64/mce/modules/cpu-keepalive.so'|sha256sum -c -
 mkdir -p /dev/input /run/mce /var/lib/mce
 printf '[Modules]\nModules=cpu-keepalive;\n' >/etc/mce/99-test.ini
 /usr/libexec/marble-official/mce/mce --force-stderr -v -v >/run/lab-mce.log 2>&1 &
 mce=$!
 sleep 1
 kill -0 "$mce" || { tail -12 /run/lab-mce.log;exit 62; }
 grep -Fq '/cpu-keepalive.so' /proc/"$mce"/maps
 echo "mce_service=$mce"
fi
end(){
 rc=$?
 trap - EXIT
 [ ! -f /run/window ] || cat /run/window
 if [ "$rc" != 0 ];then grep -Ei "timerfd|alarm|rtc|resume|wake" /run/dsme.log |tail -63;else grep -Ei 'timerfd alarm|iphb started|wakeup delay|whole-second timerfd' /run/dsme.log|tail -17;fi
 if [ -e /run/lab-mce.log ];then grep -Ei 'keepalive wakeup|rtc wakeup|keepalive.*lock' /run/lab-mce.log|tail -12 || :; fi
 echo "dsme_rc=$rc"
 exit "$rc"
}
trap end EXIT
if [ "$variant" = rpm ];then
 /usr/sbin/dsme-server -l stderr -v debug -p /usr/lib64/dsme/startup.so >/run/dsme.log 2>&1 &
else
 /usr/sbin/dsme-server -l stderr -v debug -p /usr/lib64/dsme/dbusproxy.so -p /usr/lib64/dsme/iphb.so -p /usr/lib64/dsme/dbusautoconnector.so > /run/dsme.log 2>&1 &
fi
server=$!
# Normally the parent watchdog process handles the daemon signals.
trap '' HUP USR1
# Allow the stock RTC UIE initialization measurements to finish.
sleep 8
[ "$1" != paired ] || sleep 5
kill -0 "$server"
grep -Fq 'using timerfd alarm to resume' /run/dsme.log
[ -S /dev/shm/iphb ]
echo "dsme_server=$server"
[ -z "$(cat /sys/class/rtc/rtc0/wakealarm)" ]
if [ "$variant" != official ];then
 if [ "$variant" = rpm ];then
  grep -Fq '/usr/lib64/dsme/startup.so' /proc/"$server"/maps
  [ "$(tr '\000' ' ' </proc/"$server"/cmdline)" = '/usr/sbin/dsme-server -l stderr -v debug -p /usr/lib64/dsme/startup.so ' ] ||exit 70
  echo 'dsme_loader=/usr/lib64/dsme/startup.so|mapped=1'
  grep -Fq '/usr/lib64/dsme/marble-iphb.so' /proc/"$server"/maps
  if grep -Fq '/usr/lib64/dsme/iphb.so' /proc/"$server"/maps;then exit 69;fi
 else
  grep -Fq '/usr/lib64/dsme/iphb.so' /proc/"$server"/maps
 fi
 echo "plugin_active=$variant"
 for file in /proc/"$server"/fdinfo/*;do
  awk '$1=="tfd:" {print $2, $4}' "$file" |while read -r fd flag;do
   target=$(readlink "/proc/$server/fd/$fd"||:)
   echo "watch_fd=$fd|events=$flag|target=$target"
  done
 done
fi
wakes(){
 grep -F "got keepalive wakeup from" /run/lab-mce.log|grep -Fc "pid=$server uid=0" || :
}
timers(){
 grep -Fc "timerfd alarm: triggered" /run/dsme.log || :
}
if [ "$1" = paired ];then
 if grep -qw mce_cpu_keepalive /sys/power/wake_lock;then exit 64;fi
 echo 'before_lock=clear'
 starts=$(wakes)
 old_timers=$(timers)
 old_irqs=$(awk '/rtc-pl031/ {print $2+$3}' /proc/interrupts)
 echo "prior_notifications=$starts|triggers=$old_timers|rtc=$old_irqs"
fi
action=$1
case "$action" in auto|paired) action=iphb;;esac
: > /run/window
/run/listener "$server" "$action" > /run/window 2>&1 &
listener=$!
i=0
until grep -q '^armed=' /run/window;do
 i=$((i+1)); [ "$i" -lt 20 ] ||exit 21
 "$bb" sleep 0.05
done
case "$1" in
 iphb|auto|paired)
  i=0
  until grep -Eq 'wakeup delay [5-7]$' /run/dsme.log;do
    i=$((i+1)); [ "$i" -lt 30 ] ||exit 22
    "$bb" sleep 0.05
  done
  grep -i 'rtc-pl031' /proc/interrupts
  if [ "$1" != iphb ];then
    echo 'action=mce|direct_alarm=0'
    if [ -x /run/delayed ];then
      /run/delayed "$server"
    else
      /run/automatic
    fi
  else
    echo 'action=freeze|direct_alarm=0'
    echo freeze >/sys/power/state
  fi
  grep -i rtc-pl031 /proc/interrupts
  ;;
 cancel) echo 'action=cancel|direct_alarm=0';;
 *)exit 23;;
esac
wait "$listener"
if [ "$1" = paired ];then
 kill -0 "$mce"
 stops=$(wakes)
 new_timers=$(timers)
 new_irqs=$(awk '/rtc-pl031/ {print $2+$3}' /proc/interrupts)
 echo "later_notifications=$stops|triggers=$new_timers|rtc=$new_irqs"
 [ "$((stops-starts))" = 1 ] && [ "$((new_timers-old_timers))" = 1 ] && [ "$((new_irqs-old_irqs))" = 1 ] || exit 63
 echo 'wakeup_delta=1|mce_received=1|dsme_alarm=1|rtc_irq=1'
 echo "locks_after_resume=$(cat /sys/power/wake_lock)"
 grep -qw mce_cpu_keepalive /sys/power/wake_lock ||exit 65
 if grep -qw mce_rtc_wakeup /sys/power/wake_lock;then exit 66;fi
 echo 'resume_lock=mce_cpu_keepalive|rtc_lock=clear'
 i=0
 while grep -qw mce_cpu_keepalive /sys/power/wake_lock;do
    i=$((i+1)); [ "$i" -lt 80 ] ||exit 67
    "$bb" sleep 0.1
 done
 [ "$i" -gt 20 ] ||exit 68
 echo "released_lock=pass|polls=$i"
 if [ -r /sys/kernel/debug/wakeup_sources ];then
  awk 'NR==1||/eventpoll|timerfd|mce_cpu_keepalive|mce_rtc_wakeup|dsme_rtc_input/ {print "wake_stat=" $0}' /sys/kernel/debug/wakeup_sources
 fi
 echo "locks_at_end=$(cat /sys/power/wake_lock)"
 [ "$(cat /sys/power/autosleep)" = off ]
fi
kill -0 "$server"
[ -z "$(cat /sys/class/rtc/rtc0/wakealarm)" ]
echo 'alarm_after=clear'

if [ "$variant" = rpm ];then
 kill -TERM "$server"
 wait "$server" || :
 /bin/sh /run/transaction rollback
fi
