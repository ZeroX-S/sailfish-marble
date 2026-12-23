#!/bin/sh
# Compatibility target for UDisks2 on the trial profile's first local account.
# Never inspect the contents of a mount, remove files, or take over an
# unrelated directory. A symlink may precede insertion of removable media.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
[ "$(id -u)" = 0 ] ||exit 40
[ "$#" = 0 ] ||exit 41
[ "$(id -u defaultuser)" = 100000 ] && [ "$(id -g defaultuser)" = 100000 ] ||exit 42
[ "$(awk '$1=="UID_MIN"{print $2}' /etc/login.defs)" = 100000 ] ||exit 43
job=/usr/lib/oneshot.d/udisks2-symlink-mount-path
marker=/etc/oneshot.d/0/late/udisks2-symlink-mount-path
[ ! -L "$job" ] && [ -f "$job" ] ||exit 44
echo "09fe9bc20d093feeafa1a683337b90e94d5005ab3914b969962c850e13eec9c7  $job" |sha256sum -c - >/dev/null ||exit 45
for dir in /media /run;do
 [ -d "$dir" ] && [ ! -L "$dir" ] && [ "$(readlink -f "$dir")" = "$dir" ] ||exit 46
 [ "$(stat -c %u:%g "$dir")" = 0:0 ] ||exit 46
done
path=/media/sdcard
target=/run/media/defaultuser
[ ! -L /run/media ] && [ ! -L "$target" ] ||exit 47
if [ -e /run/media ];then
 [ -d /run/media ] && [ "$(stat -c %u:%g /run/media)" = 0:0 ] ||exit 47
fi
if [ -e "$target" ] && [ ! -d "$target" ];then exit 47;fi
if [ -L "$path" ];then
 [ "$(readlink "$path")" = "$target" ] ||exit 48
 echo 'media_link=already-correct'
 exit 0
fi
[ ! -e "$path" ] ||exit 49
if [ ! -L "$marker" ] && [ ! -e "$marker" ];then
 echo 'media_link=not-queued'
 exit 0
fi
[ -L "$marker" ] && [ "$(readlink "$marker")" = "$job" ] ||exit 50
# No rename or replacement. -T also refuses a directory at the destination.
ln -sT "$target" "$path" ||exit 51
[ -L "$path" ] && [ "$(readlink "$path")" = "$target" ] ||exit 52
echo 'media_link=created'
