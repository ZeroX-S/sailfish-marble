#!/bin/sh
# Operate on *copies* under a unique temporary work directory. No Android
# process is launched. The new namespace is destroyed when this script exits.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
case "$PWD" in /run/mbl-init-trial.????????) ;; *)exit 24;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
[ "$(readlink /proc/self/ns/net)" != "$(readlink /proc/1/ns/net)" ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
work=$PWD
name=$(basename "$work")
mkdir trial
mount -t tmpfs -o size=4m,nosuid,nodev,noexec,mode=0700 tmpfs trial
cd trial
[ "$(findmnt -rn -o FSTYPE --mountpoint "$PWD")" = tmpfs ]
lab=$PWD
root=$lab/copy
views=$lab/sidecar
mkdir copy sidecar defs
sha256sum -c - <<'PINS'
314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982  /run/marble-halium/android.conf
08047dfbc7c3ba61fd5856c2f6b019fa55ff2ec047db2b89e5cb82e3aa56ae80  /etc/marble-halium/codec2-software/android.conf
30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409  /usr/libexec/marble-official/start-android
PINS
capture=/run/marble-halium/root
cp /run/marble-halium/android.conf baseline.conf
(cd "$capture";sha256sum -c "$work/before.sha256")
(cd "$work";sha256sum -c after.sha256)
[ "$(wc -l < "$work/policy.conf")" = 7 ]
while read -r key eq source destination type options a b;do
 [ "$key:$eq:$source:$type:$options:$a:$b" = "lxc.mount.entry:=:/run/marble-halium/init-policy/$destination:none:bind,ro:0:0" ]
 case "$destination" in system/bin/on-post-data.sh|vendor/etc/init/*.rc) ;;*)exit 41;;esac
 case "$destination" in *..*|*/./*)exit 42;;esac
 [ ! -L "$capture/$destination" ] && [ ! -L "$work/$destination" ] ||exit 43
 mkdir -p "$root/$(dirname "$destination")" "$views/$(dirname "$destination")"
 cp -p "$capture/$destination" "$root/$destination"
 cp "$work/$destination" "$views/$destination"
 case "$destination" in
  *.sh) chmod 755 "$views/$destination";chown 0:2000 "$views/$destination";sh -n "$views/$destination";;
  *) chmod 644 "$views/$destination";;
 esac
 [ "$(stat -c %u:%g:%a "$views/$destination")" = "$(stat -c %u:%g:%a "$capture/$destination")" ]
 [ "$(stat -c %d:%i "$root/$destination")" != "$(stat -c %d:%i "$capture/$destination")" ]
done < "$work/policy.conf"
(cd "$root";sha256sum -c "$work/before.sha256" > "$lab/unmodified")
(cd "$views";sha256sum -c "$work/after.sha256" > "$lab/changed")
sed "s@/run/marble-halium/init-policy/@$views/@g" "$work/policy.conf" > entries
cat baseline.conf entries > candidate.conf
parse(){
 lxc-info -P "$lab/defs" -n "$name" --rcfile="$lab/$1" -s -H
}
for config in baseline.conf candidate.conf;do
 result=$(parse "$config")
 [ "$result" = STOPPED ]
 echo "parsed=$config|container=$result"
done
cp candidate.conf invalid.conf
printf '\nlxc.this_key_does_not_exist = malformed\n' >> invalid.conf
if parse invalid.conf > invalid.log 2>&1;then exit 45;fi
grep -Fq 'Unsupported config key' invalid.log
echo 'invalid_config=refused'
# Verify rollback after each possible interruption between two file binds.
verify_old(){
 (cd "$root";sha256sum -c "$work/before.sha256" > "$lab/restored")
 cmp restored unmodified
 while read -r _ rel; do
  [ "$(findmnt -rn -o TARGET --target "$root/$rel")" = "$lab" ] ||exit 55
 done < "$work/before.sha256"
}
for limit in 1 2 3 4 5 6 7;do
 stack=
 count=0
 while read -r key eq src dest options;do
  [ "$src" = "$views/$dest" ] && [ "$options" = 'none bind,ro 0 0' ] ||exit 46
  mount --bind "$src" "$root/$dest"
  stack="$dest $stack"
  mount -o remount,bind,ro,nosuid,nodev,noexec "$root/$dest"
  [ "$(stat -Lc %d:%i "$root/$dest")" = "$(stat -Lc %d:%i "$src")" ]
  opts=$(findmnt -rn -o OPTIONS --mountpoint "$root/$dest")
  case ",$opts," in *,ro,*) ;; *) exit 47;; esac
  count=$((count+1))
  [ "$count" != "$limit" ] || break
 done < entries
 [ "$count" = "$limit" ]
 if [ "$limit" = 7 ];then
  (cd "$root";sha256sum -c "$work/after.sha256")
  if grep -Eq 'bootctl|mark-boot-successful' "$root/system/bin/on-post-data.sh";then exit 48;fi
  if grep -Eq '^[[:space:]]*(service|interface) ' "$root/vendor/etc/init/android.hardware.boot@1.2-service.rc";then exit 49;fi
  [ "$(grep -hEc '^[[:space:]]+disabled$' "$root"/vendor/etc/init/*.rc |awk '{n+=$1} END{print n}')" = 5 ]
  if grep -Eq '^[[:space:]]*start vendor.ipacm$' "$root/vendor/etc/init/ipacm.rc";then exit 51;fi
  echo "view=verified|files=7|read_only=7|class_holds=5|automatic_slot_commands=0"
 fi
 for dest in $stack;do umount "$root/$dest";done
 verify_old
 echo "restored_after=$limit|content=original|mounts=0"
 sleep .25
done
# A changed image must not be patched by position.
printf '\n' >> "$root/system/bin/on-post-data.sh"
if (cd "$root";sha256sum -c "$work/before.sha256") > mismatch.log 2>&1;then exit 53;fi
grep -Fq 'system/bin/on-post-data.sh: FAILED' mismatch.log
echo "image_drift=refused"
cp -p "$capture/system/bin/on-post-data.sh" "$root/system/bin/on-post-data.sh"
verify_old
cmp baseline.conf /run/marble-halium/android.conf
(cd "$capture";sha256sum -c "$work/before.sha256" > "$lab/live-final")
cmp unmodified live-final
echo "end=private-files-restored|stopped_instance=1|active_config_unchanged=1|launches=0"
cd "$work"
umount trial
