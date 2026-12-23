#!/bin/bash
# Chroot under separate mount, PID, IPC, network and UTS namespaces. Never
# mount any storage device, user's home or host service socket in the guest.
set -euo pipefail
export LC_ALL=C
name=${1:?new guest name}
op=${2:?operation}
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][A-Za-z0-9]+/integration(/revision2)?$ && "$(pwd -P)" = "$PWD" ]]
[[ "$name" =~ ^lab[0-9]+$ && "$op" =~ ^(inventory|prepare|install|undo|legacy|upgrade|downgrade)$ ]]
if [ "$(id -u)" != 0 ];then
 exec sudo -n timeout -k 5 240 unshare --mount --net --pid --fork --kill-child --ipc --uts /bin/bash "$0" "$name" "$op"
fi
[ "$$" = 1 ] || exit 31
mount --make-rprivate /
r=$PWD/$name
if [ ! -e "$r" ];then
 mkdir -m700 "$r"
 cp -a --reflink=auto seed/. "$r/"
 chmod 700 "$r"
fi
[ ! -L "$r" ] && [ "$(stat -c %u:%a "$r")" = 0:700 ] ||exit 32
for k in proc dev run tmp sys;do
 [ -d "$r/$k" ] && [ ! -L "$r/$k" ] || exit 33
done
[ -z "$(find "$r/dev" "$r/sys" "$r/run" -mindepth 1 -print -quit)" ]
mount -t proc -o nosuid,noexec,nodev proc "$r/proc"
mount -t tmpfs -o nosuid,noexec tmpfs "$r/dev"
for node in null urandom random zero;do touch "$r/dev/$node";mount --bind "/dev/$node" "$r/dev/$node";done
mount -t tmpfs -o nosuid,nodev tmpfs "$r/run"
mkdir -p "$r/run"/{in,out}
(cd final1;sha256sum --quiet -c ../final.sha256)
sha256sum --quiet -c extra.sha256 runtime.sha256
(cd packaging;sha256sum --quiet -c SHA256SUMS)
inputs=(extra final1/board final1/base packaging pkg01/new stock)
case "$op" in
 legacy|upgrade|downgrade)
  (cd legacy;sha256sum --quiet -c SHA256SUMS)
  inputs+=(legacy);;
esac
for part in "${inputs[@]}";do
 dest="$r/run/in/${part##*/}"
 mkdir "$dest"
 mount --bind "$PWD/$part" "$dest"
 mount -o remount,bind,ro,nodev,noexec,nosuid "$dest"
done
cp guest.sh radio.sh display-posttrans.sh "$r/run/"
cp known.tsv installed.tsv "$r/run/in/"
vendor=$r/var/lib/marble-halium/partitions/vendor/firmware
[[ "$(realpath -m "$vendor")" = "$vendor" ]]
install -Dm644 private/vpu20_4v.mbn "$vendor/vpu20_4v.mbn"
[ ! -e "$r/run/systemd/system" ]
[ ! -e "$r/dev/sda" ]
result=0
chroot "$r" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LC_ALL=C SYSTEMD_OFFLINE=1 /bin/sh /run/guest.sh "$op" ||result=$?
dst="reports/$name-$op";mkdir -p "$dst"
cp -a "$r/run/out/." "$dst/"
if [ "$result" -eq 0 ];then
 case "$op" in
 prepare|legacy)
   python3 -I manifest.py "$r" > "$dst/snapshot.json"
   python3 -I reconcile.py "$r" "$op";;
 undo|downgrade)
   previous=prepare
   if [ "$op" = downgrade ];then previous=legacy;fi
   cmp "reports/$name-$previous/semantic.sha256" "$dst/semantic.sha256"
   echo 'system_defaults_and_ldconfig=identical'
   python3 -I manifest.py "$r" > "$dst/raw.json"
   python3 -I reconcile.py "$r" "$op"
   python3 -I manifest.py "$r" > "$dst/snapshot.json"
   cmp "reports/$name-$previous/snapshot.json" "$dst/snapshot.json"
   echo 'scoped_snapshot=identical';;
 esac
fi
chown -R "$SUDO_UID:$SUDO_GID" "$dst"
echo "offline_operation=$op|root=$name|result=$result"
exit "$result"
