#!/bin/sh
# The prep script already copied and verified a complete disposable launch tree.
# Keep the real stage, all devices, user data and Android services out of this namespace.
set -eu
umask 077
top=$1
case "$top" in /run/mbl-estage.????????) ;;*)exit 50;;esac
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
mount --make-rprivate /
view=$top/ram/try/view
stage=$view/run/marble-halium
copy=$stage/root
out=$stage/hardware-policy
pkg=$view/usr/share/marble-init-policy
[ -d "$out" ] && [ ! -L "$out" ] && [ "$(stat -c %a "$stage")" = 700 ]
[ "$(findmnt -rn -o FSTYPE --target "$view")" = tmpfs ]
[ "$(stat -Lc %d "$copy")" != "$(stat -Lc %d /run/marble-halium/root)" ]
sha256sum -c - <<'PINS'
26fc8df26e983eb2cbb7ec4ea21247a843af73a05ea1115bcf989ff5025c5892  /usr/bin/lxc-start
9c063fe7184752dbaa6abc74de747064a3f0378d2c2a922cb3815d0646ea0455  /usr/lib64/liblxc.so.1
PINS
bb=/usr/libexec/marble-official/busybox
echo "c81179ae932b199f94cb226861ce7589fc83ba9d22c4a7ff9ea584b9506ba0b1  $pkg/scope.conf" |sha256sum -c -
echo "80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db  $pkg/candidate.sha256" |sha256sum -c -
[ "$(stat -c %a:%u:%g /run/marble-halium)" = 755:0:0 ]
[ ! -e /run/marble-halium/hardware-policy ]
for ns in mnt pid ipc uts net;do echo "parent_ns=$ns|$(readlink /proc/self/ns/$ns)";done
# Identical absolute mount entries can only resolve to this private shadow.
mount --bind "$stage" /run/marble-halium
[ "$(stat -c %d:%i "$stage")" = "$(stat -c %d:%i /run/marble-halium)" ]
[ "$(stat -c %d:%i "$copy")" = "$(stat -c %d:%i /run/marble-halium/root)" ]
[ ! -e /run/marble-halium/socket ] && [ ! -e /run/marble-halium/properties ]
[ ! -e "$copy/init" ] && [ ! -e "$copy/system/bin/sh" ] && [ ! -e "$copy/system/bin/init" ]
[ ! -e "$copy/dev" ] && [ ! -e "$copy/bin" ]
mkdir -p "$copy/bin" "$copy/proc" "$copy/tmp" "$copy/dev" "$copy/sys" "$copy/evidence"
cp "$bb" "$copy/bin/busybox";chmod 755 "$copy/bin/busybox"
for f in awk grep sha256sum find stat readlink cut wc cat;do ln -s busybox "$copy/bin/$f";done
cp "$top/guest.sh" "$copy/guest.sh"
cp "$pkg/candidate.sha256" "$copy/candidate.sha256"
[ -z "$(find "$copy" -type c -o -type b)" ]
[ "$(find "$copy" -type f |wc -l)" = 220 ]
(cd "$copy"; "$bb" sha256sum -s -c "$pkg/host.sha256")
[ -d "$top/ram/try/defs" ]
defs=$top/ram/try/defs
name=marble-view-${top##*.}
[ "$(lxc-info -P "$defs" -n "$name" -sH 2>/dev/null ||:)" != RUNNING ]
mkdir "$defs/$name"
config=$defs/$name/config
cat >"$config" <<'CFG'
lxc.rootfs.path = dir:/run/marble-halium/root
lxc.arch = aarch64
lxc.uts.name = marble-view
lxc.net.0.type = empty
lxc.tty.max = 0
lxc.pty.max = 0
lxc.console.path = none
lxc.autodev = 0
lxc.cap.keep = none
lxc.no_new_privs = 1
lxc.init.cmd = /bin/busybox sh /guest.sh
lxc.mount.entry = proc proc proc ro,nosuid,nodev,noexec 0 0
CFG
cat "$pkg/scope.conf" >>"$config"
[ "$(grep -c '^lxc.mount.entry = ' "$config")" = 42 ]
[ "$(lxc-info -P "$defs" -n "$name" -sH)" = STOPPED ]
for x in /sys/fs/cgroup/lxc.*."$name" /run/lxc/"$name"*;do [ ! -e "$x" ];done
capture_links(){
 awk -v copy="$copy/" 'index($5,copy)==1 || index($5,"/run/marble-halium/root/")==1 {print $1,$2,$3,$5,$6}' /proc/self/mountinfo |sort
}
capture_links >"$defs/links-before"
echo "nested_before=$(wc -l < "$defs/links-before")"
echo "lxc_before=STOPPED|name=$name|scope_entries=41|isolated=1"
n=0
while read -r h p;do
 n=$((n+1))
 echo "source=$n|file=$p|device_inode=$(stat -c %d:%i "$out/$p")"
done < "$pkg/candidate.sha256"
rc=0
"$bb" timeout -k 2 13 lxc-start -P "$defs" -n "$name" -f "$config" -F -l INFO -o "$defs/events.log" > "$defs/console" 2>&1 ||rc=$?
echo "lxc_exit=$rc"
if [ -f "$copy/evidence/status" ];then cat "$copy/evidence/status";fi
if [ "$rc" != 0 ] || ! grep -Fxq 'probe=finished' "$copy/evidence/status";then
 head -10 "$defs/console"|cut -c1-219
 grep -Ei 'error|fail|warn|denied|init process|exited|exiting|started|device' "$defs/events.log" |tail -22|cut -c1-215
 exit 60
fi
end_state=$(lxc-info -P "$defs" -n "$name" -sH)
echo "state_after=$end_state"
[ "$end_state" = STOPPED ] ||exit 63
for x in /sys/fs/cgroup/lxc.*."$name" /run/lxc/"$name"*;do [ ! -e "$x" ] ||exit 61;done
echo "groups_clean=1"
(cd "$copy"; "$bb" sha256sum -s -c "$pkg/host.sha256") ||exit 64
capture_links >"$defs/links-after"
echo "nested_after=$(wc -l < "$defs/links-after")"
cmp "$defs/links-before" "$defs/links-after" ||exit 65
[ -z "$(awk -v path="$copy/" 'index($5,path)==1 {print $1}' /proc/self/mountinfo)" ] || exit 66
echo 'lxc_after=STOPPED|originals=217|temporary_groups=0|android_commands=0'
