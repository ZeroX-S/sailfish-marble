#!/bin/sh
# All writable objects are under lab. No commands from test rc files are run.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
work=$PWD
case "$work" in /run/mbl-bind2.????????) ;;*)exit 19;;esac
[ "$1" = 1445 ] && [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||exit 20
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
mkdir lab
mount -t tmpfs -o size=4m,nodev,nosuid,noexec,mode=0700 tmpfs "$work/lab"
cd lab
lab=$PWD
root=$lab/mirror
source=/proc/$1/root
name=$(basename "$work")
mkdir "$root" "$lab/defs"
[ "$(findmnt -rn -o FSTYPE --mountpoint "$lab")" = tmpfs ]
echo "isolation=private|net=lo|tmpfs_mib=4|cpu=0|execute_rc=0"
(cd "$source";sha256sum -c "$work/source.sha256") > actual
(cd "$work";sha256sum -c candidate.sha256) > proposed
[ "$(wc -l < actual)" = 37 ] && cmp actual proposed ||exit 22
cp /run/marble-halium/android.conf old.conf
printf '%s  %s\n' 314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982 old.conf |sha256sum -c -
sed "s@/run/marble-halium/hardware-policy/@$work/@g" "$work/scope.conf" > entries
cat old.conf entries > proposed.conf
[ "$(wc -l < entries)" = 37 ]
# Validate configuration parsing using a random stopped test identity.
for file in old.conf proposed.conf;do
 status=$(lxc-info -P "$lab/defs" -n "$name" --rcfile="$lab/$file" -s -H)
 [ "$status" = STOPPED ]
 echo "read_config=$file|state=$status"
done
cp proposed.conf reject.conf
printf '\nlxc.unsupported_marble_test = 1\n' >> reject.conf
if lxc-info -P "$lab/defs" -n "$name" --rcfile="$lab/reject.conf" -s -H >invalid 2>&1;then exit 23;fi
grep -Fq 'Unsupported config key' invalid
echo 'malformed=refused'
while read -r key eq src dst type opt a b;do
 [ "$key:$eq:$src:$type:$opt:$a:$b" = "lxc.mount.entry:=:$work/$dst:none:bind,ro:0:0" ]
 case "$dst" in system/bin/on-post-data.sh|system/etc/init/*.rc|vendor/etc/init/*.rc) ;;*)exit 24;;esac
 case "$dst" in *..*|*/./*)exit 25;;esac
 [ -f "$src" ] && [ ! -L "$src" ] && [ ! -L "$source/$dst" ] ||exit 26
 mkdir -p "$root/$(dirname "$dst")"
 cp -p "$source/$dst" "$root/$dst"
 case "$dst" in
  *.sh) chmod 755 "$src";chown 0:2000 "$src";sh -n "$src";;
  *) chmod 644 "$src";;
 esac
 [ "$(stat -c %u:%g:%a "$root/$dst")" = "$(stat -c %u:%g:%a "$src")" ]
 [ "$(stat -c %d "$root/$dst")" != "$(stat -c %d "$source/$dst")" ]
done < entries
(cd "$root";sha256sum -c "$work/source.sha256")|cmp - actual
verify(){
 (cd "$root";sha256sum -c "$work/source.sha256" > "$lab/check")
 cmp check actual
 [ -z "$(awk -v dir="$root/" 'index($5,dir)==1 {print $5}' /proc/self/mountinfo)" ]
}
i=0
while read -r _ _ src dst options;do
 [ "$options" = 'none bind,ro 0 0' ] && [ "$src" = "$work/$dst" ] ||exit 29
 mount --bind "$src" "$root/$dst"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$root/$dst"
 [ "$(stat -Lc %d:%i "$root/$dst")" = "$(stat -Lc %d:%i "$src")" ] ||exit 30
 opts=$(findmnt -nro OPTIONS --mountpoint "$root/$dst")
 case ",$opts," in *,ro,*) ;;*)exit 31;;esac
 i=$((i+1))
 echo "bound=$i|$dst"
 sleep .05
done < entries
[ "$i" = 37 ]
(cd "$root";sha256sum -c "$work/candidate.sha256") > installed
cmp installed proposed
grep -Fxq '    interface android.hardware.health@2.1::IHealth default' "$root/vendor/etc/init/android.hardware.health@2.1-service.rc"
if grep -Eq 'bootctl|mark-boot-successful' "$root/system/bin/on-post-data.sh";then exit 32;fi
if grep -Eh '^[[:space:]]*(class_start (main|hal|core|late_start|charger)|onrestart class_restart |start poweroffm64|service vendor_flash_recovery)' "$root"/system/etc/init/*.rc "$root"/system/etc/init/hw/*.rc "$root"/vendor/etc/init/*.rc;then exit 33;fi
echo 'checked=37|readonly=37|health_declaration=present|slot_request=0'
awk '{pairs[NR]=$4} END{for(i=NR;i>0;i--)print pairs[i]}' entries > reverse
while read -r dst;do
 umount "$root/$dst"
 cmp "$root/$dst" "$source/$dst"
 echo "reverted=$i|$dst"
 i=$((i-1))
 sleep .04
done < reverse
[ "$i" = 0 ]
verify
echo "restored=37|copies_match=1|private_mounts=0"
target=vendor/etc/init/android.hardware.health@2.1-service.rc
printf '\n# wrong revision\n' >> "$root/$target"
if (cd "$root";sha256sum -c "$work/source.sha256" > "$lab/refused" 2>&1);then exit 34;fi
grep -Fq "$target: FAILED" refused
cp -p "$source/$target" "$root/$target"
verify
echo 'drift=refused|restored=37'
cmp old.conf /run/marble-halium/android.conf
(cd "$source";sha256sum -c "$work/source.sha256") > last
cmp actual last
cd "$work"
umount lab
