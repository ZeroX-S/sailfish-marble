#!/bin/sh
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for file in /etc/usb-moded/dyn-modes/*.ini;do
 sha256sum "$file"
 rpm -qf "$file" --qf 'owner=%{NAME}|%{VERSION}-%{RELEASE}|%{SHA1HEADER}\n'
 stat -c '%F|%a' "$file"
 grep -E '^\[|[[:alnum:]]+.*=' "$file" |grep -viE 'mac|serial|pass' || :
done
stat -c '%a %U %G' /var/lib/usb-moded/usb-moded.ini
echo "user_home=$(findmnt -n -o SOURCE,FSTYPE --target /home)"
if [ -b /dev/sailfish/home ]; then echo 'user_lv=present';fi
echo "devmode_unit=$(systemctl is-enabled marble-usb-mtp-window.service || :)"
rpm -q --whatprovides /etc/usb-moded/dyn-modes/developer_mode-android.ini
rpm -q --whatprovides /etc/usb-moded/dyn-modes/00-marble-official-developer.ini
for u in /usr/libexec/mtp_service /usr/lib64/mtp/libfsstorage.so /usr/lib64/libbuteomtp.so.1.0.0 /usr/sbin/usb_moded;do
 [ ! -r "$u" ] || sha256sum "$u"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
