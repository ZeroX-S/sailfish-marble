#!/bin/sh
# The already queued UDisks compatibility link is the only allowed job.
# No media, directory or user file is deleted. Never start a service.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset MIC_RUN USER GROUP
test "$(id -u)" = 0
[ "$#" = 1 ] ||exit 70
case "$1" in --inspect|--repair|--restore) ;;*)exit 71;;esac
unset CDPATH
cd /
job=udisks2-symlink-mount-path
q=/etc/oneshot.d/0/late
source=/usr/lib/oneshot.d/$job
entry=$q/$job
alias_path=/media/sdcard
alias_target=/run/media/defaultuser
link(){ [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ] && [ "$(stat -c %u:%g:%h "$1")" = 0:0:1 ]; }
none(){ [ ! -e "$1" ] && [ ! -L "$1" ]; }
for dir in /media /etc /etc/oneshot.d /etc/oneshot.d/0 "$q" /usr/lib/oneshot.d;do
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ "$(readlink -f "$dir")" = "$dir" ] ||exit 72
  [ "$(stat -c %u:%g "$dir")" = 0:0 ] && [ "$(($(stat -c 0%a "$dir") & 0022))" = 0 ] ||exit 72
done
echo "4d8a19ba6f022d8fde8646e8d474478677e4b2cd454781191bdd0349ca768215  /usr/bin/oneshot
09fe9bc20d093feeafa1a683337b90e94d5005ab3914b969962c850e13eec9c7  $source" | sha256sum -c - >/dev/null
[ "$(id -u defaultuser):$(id -g defaultuser)" = 100000:100000 ] ||exit 73
[ ! -L /run/media ] && none "$alias_target" ||exit 74
awk '$5=="/media" || $5=="/media/sdcard" || index($5,"/media/sdcard/")==1 || $5=="/run/media/defaultuser" || index($5,"/run/media/defaultuser/")==1 {found=1} END{exit found+0}' /proc/self/mountinfo
if link "$entry" "$source" && none "$alias_path";then
 state=pending
elif none "$entry" && link "$alias_path" "$alias_target";then
 state=repaired
else
 echo 'repair=blocked|reason=foreign-state'
 exit 75
fi
echo "initial=$state"
[ "$1" != --inspect ] ||exit 0
if [ "$1" = --restore ];then
 [ "$state" = repaired ] ||exit 76
 ln -sT "$source" "$entry"
 link "$entry" "$source" && link "$alias_path" "$alias_target" ||exit 77
 rm -- "$alias_path"
 link "$entry" "$source" && none "$alias_path"
 echo 'final=pending|queued=1|media_link=absent'
 exit
fi
[ "$state" = pending ] ||exit 78
[ "$(find "$q" -maxdepth 1 -type l -print)" = "$entry" ] ||exit 79
rollback(){
 rc=$?
 trap - EXIT HUP INT TERM
 if none "$entry";then ln -sT "$source" "$entry" ||exit 80;fi
 if link "$entry" "$source" && link "$alias_path" "$alias_target";then rm -- "$alias_path" ||exit 81;fi
 exit "$rc"
}
trap rollback EXIT
trap 'exit 82' HUP TERM INT
(
MEDIA_PROGRAM
)
link "$alias_path" "$alias_target" && link "$entry" "$source" ||exit 83
# Execute just the pinned, upstream job. Do not run other pending tasks.
# Its own existing-link branch exits before loginctl, rmdir or ln.
"$entry"
link "$alias_path" "$alias_target" && link "$entry" "$source" ||exit 84
# This is the same queue action as /usr/bin/oneshot after a successful job.
rm -- "$entry"
none "$entry" && link "$alias_path" "$alias_target" ||exit 85
trap - EXIT HUP INT TERM
echo 'final=repaired|queued=0|media_link=canonical|job_status=0'
