#!/bin/sh
# Read only known root tasks and their output metadata. No user home or bus activation.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u)" = 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|os=5.3.0.26|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' oneshot timed-qt5 ssu ssu-vendor-data-jolla mms-engine dconf udisks2 jolla-common-configurations adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|ram=$(awk '/MemAvailable:/{print $2}' /proc/meminfo)"
for n in lipstick pulseaudio mce dsme-server sensorfwd systemd-journald usb_moded timed;do
 p=$(pidof "$n")
 echo "process=$n|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)"
done
for svc in oneshot-root.service oneshot-root-late.service init-done.service systemd-hostnamed.service;do
 echo "unit=$svc"
 "$bb" timeout -k 1 5 systemctl show "$svc" -p LoadState -p ActiveState -p SubState -p Result -p ExecMainStatus -p ExecMainStartTimestampMonotonic -p ExecMainExitTimestampMonotonic -p DropInPaths
done
for script in dconf-update groupadd-user.later hostname-setup remove-fimage-from-fstab remove-swap-from-fstab setcaps-timed.sh ssu-update-repos ssu-vendor-data-jolla-rpm-import-keys udisks2-symlink-mount-path;do
 f=/usr/lib/oneshot.d/$script
 if [ -f "$f" ];then sha256sum "$f";fi
 for part in 0 0/late;do
    p=/etc/oneshot.d/$part/$script
    if [ -L "$p" ];then echo "pending=$part/$script|known_target=$([ "$(readlink "$p")" = "$f" ] && echo yes ||echo no)";fi
 done
done
for sub in 0 0/late group.d newuser;do
 path=/etc/oneshot.d/$sub
 if [ -d "$path" ];then echo "queue=$sub|links=$(find "$path" -maxdepth 1 -type l|wc -l)|regular=$(find "$path" -maxdepth 1 -type f|wc -l)";else echo "queue=$sub|absent";fi
done
for p in /usr/bin/oneshot /usr/bin/add-oneshot /usr/bin/groupadd-user /usr/bin/timed /usr/sbin/mms-engine /usr/lib/systemd/user/timed.service;do
 [ -f "$p" ] && sha256sum "$p"
done
for p in /usr/bin/timed /usr/sbin/mms-engine;do
 echo "cap=$p|$(getcap "$p")"
done
pid=$(pidof timed)
grep -E '^(CapEff|CapPrm|CapAmb|NoNewPrivs)' "/proc/$pid/status"
if [ -L /media/sdcard ];then
 case "$(readlink /media/sdcard)" in /run/media/defaultuser) dest=regular-user;; /run/media|/run/media/) dest=unspecific;;*)dest=other;;esac
 echo "sdcard=link|type=$dest"
elif [ -d /media/sdcard ];then echo 'sdcard=directory'
else echo 'sdcard=absent';fi
if [ -s /etc/hostname ];then echo 'hostname_file=filled';else echo 'hostname_file=missing-or-empty';fi
echo "fstab_records=$(awk '!/^[#[:space:]]/&&NF{n++}END{print n+0}' /etc/fstab)"
echo "repo_count=$(find /etc/zypp/repos.d -maxdepth 1 -name '*.repo' -type f |wc -l)"
rpm -q --qf 'trust=%{VERSION}-%{RELEASE}\n' gpg-pubkey|sort
"$bb" timeout -k 2 7 taskset -c 0 nice -n 19 journalctl -b -u oneshot-root.service -u oneshot-root-late.service -o cat --no-pager |awk '
/oneshot: \/etc\/oneshot.d\/0\// {
 if ($0~/ - FAIL$/)fail++
 if ($0~/ - OK$/)ok++
 if ($0~/ - (FAIL|OK)$/) {
     n=split($2,w,"/")
     if(w[n]~/^(dconf-update|groupadd-user[.]later|hostname-setup|remove-fimage-from-fstab|remove-swap-from-fstab|setcaps-timed[.]sh|ssu-update-repos|ssu-vendor-data-jolla-rpm-import-keys|udisks2-symlink-mount-path)$/) print "job="w[n]"|status="$NF
 }
}
END{print "journal_success="ok+0"|failed="fail+0}'
echo "android=$(lxc-info -n android -pH)|end=$(cat /proc/sys/kernel/random/boot_id)"
