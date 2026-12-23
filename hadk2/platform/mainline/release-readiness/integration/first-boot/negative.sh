#!/bin/sh
# Negative tests in the throw-away root only, after a successful queue run.
set -eu
[ -f /etc/marble-trial9 ] && [ -f /run/test/test-jobs.sh ] && [ ! -e /dev/block ] ||exit 60
[ "$(hostname)" = marble-build ] && [ "$(stat -c %d /)" = "$(stat -c %d /media)" ] ||exit 60
[ ! -e /run/media ] && [ ! -L /run/media ] ||exit 61
p=/media/sdcard
src=/usr/lib/oneshot.d/udisks2-symlink-mount-path
late=/etc/oneshot.d/0/late
job=$late/udisks2-symlink-mount-path
[ -L "$p" ] && [ "$(readlink "$p")" = /run/media/defaultuser ] ||exit 62
[ ! -e "$job" ] && [ ! -L "$job" ] ||exit 63
trial(){
 name=$1;want=$2
 rc=0
 /bin/sh /run/test/media-alias.sh > /run/test/child.out 2>&1 ||rc=$?
 echo "boundary=$name|rc=$rc"
 [ "$rc" = "$want" ] ||{ tail -3 /run/test/child.out;exit 64; }
}
rm "$p"
trial no-job 0
[ ! -L "$p" ]
ln -s /malformed "$job";trial stale-job 50
[ "$(readlink "$job")" = /malformed ] && [ ! -L "$p" ]
rm "$job";ln -s "$src" "$job"
ln -s /run/media/unexpected "$p";trial foreign-link 48
[ "$(readlink "$p")" = /run/media/unexpected ]
rm "$p"
mkdir "$p";mkdir "$p/kept";trial occupied-directory 49
[ -d "$p/kept" ] && [ ! -L "$p" ]
rmdir "$p/kept";rmdir "$p"
echo retained > "$p";trial ordinary-file 49
[ "$(cat "$p")" = retained ]
rm "$p"
ln -s /run/test /run/media;trial redirected-target 47
[ "$(readlink /run/media)" = /run/test ]
rm /run/media
mkdir /run/media
ln -s /run/test /run/media/defaultuser;trial redirected-user 47
rm /run/media/defaultuser
rmdir /run/media
mv "$src" "$src.saved";cp "$src.saved" "$src";printf '\n' >> "$src";trial source-drift 45
mv -f "$src.saved" "$src"
trial clean 0
[ "$(readlink "$p")" = /run/media/defaultuser ]
rm "$p"
# Verify that the compatibility link does not fabricate an insertion. Removal
# of the queued service alias is restricted to this isolated copy.
[ ! -e "$p" ] && [ ! -L "$p" ] && [ "$(readlink "$job")" = "$src" ]
rm "$job"
echo 'boundary_revert=matched|unexpected_content_removed=0'
