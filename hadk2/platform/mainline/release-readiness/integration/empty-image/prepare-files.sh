#!/bin/sh
# Inside the private target overlay, with capabilities restricted to file ops.
set -eu
test -d /run/profile && test ! -e /run/systemd && test ! -e /run/dbus
test ! -e /dev/sda && test ! -e /dev/snd && test ! -e /dev/input
cd /
bb=/usr/libexec/marble-official/busybox
"$bb" sha256sum -s -c /run/profile/before.sha256
"$bb" sha256sum -s -c /run/profile/defaults.sha256
echo 'installed_release=checked|input_files=99|defaults=2'
[ ! -s /etc/machine-id ] && [ ! -L /etc/machine-id ]
[ ! -e /etc/marble-trial9 ] && [ ! -L /etc/marble-trial9 ]
for n in apex system vendor;do [ "$(readlink "/$n")" = "/android/$n" ];done
[ -L /etc/systemd/system/quota_nld.service ] && [ "$(readlink /etc/systemd/system/quota_nld.service)" = /dev/null ]
[ "$(readlink /etc/systemd/system/multi-user.target.wants/quota_nld.service)" = /usr/lib/systemd/system/quota_nld.service ]
rm /etc/systemd/system/multi-user.target.wants/quota_nld.service
[ -L /etc/systemd/system/graphical.target.wants/marble-ab-mark-successful.service ]
if [ ! -e /android ];then mkdir /android;fi
[ ! -L /android ] && [ -d /android ] && [ -z "$(ls -A /android)" ]
for dir in dev proc run sys home;do
 [ -d "$dir" ] && [ ! -L "$dir" ] ||exit 54
done
absent(){ [ ! -e "$1" ] && [ ! -L "$1" ]; }
parent(){
 case "$1" in etc/*) ;;*)exit 55;;esac
 dir=${1%/*}
 while :;do
    [ ! -L "$dir" ] ||exit 56
    if [ -e "$dir" ];then [ -d "$dir" ] ||exit 56;fi
    case "$dir" in */*)dir=${dir%/*};;*)break;;esac
 done
 mkdir -p "${1%/*}"
}
while read -r name;do
 parent "$name"
 case "$name" in
    etc/fstab) if ! absent "$name";then [ -f "$name" ] && [ ! -L "$name" ] && [ ! -s "$name" ] ||exit 58;rm "$name";fi;;
    etc/ssu/ssu.ini) [ -f "$name" ] && [ ! -L "$name" ] ||exit 59;rm "$name";;
    *) absent "$name" ||exit 60;;
 esac
 cp /run/profile/settings/"$name" "$name"
 chmod 644 "$name"
done < /run/profile/regular
while read -r name target;do
 parent "$name"
 absent "$name" ||{ echo "collision=$name";exit 61; }
 ln -s "$target" "$name"
 if [ "$target" != /dev/null ];then [ -f "$target" ] && [ ! -L "$target" ] ||exit 62;fi
done < /run/profile/links
"$bb" sha256sum -s -c /run/profile/after.sha256
echo 'trial_profile=prepared|wants=14|masks=13|regular=4|quota_extra=removed|external_home=absent'
