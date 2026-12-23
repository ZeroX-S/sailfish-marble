# Execute only the selection part of the supplied wrapper. Exit with a
# classification where the real command would dispatch the hardware script.
set -eu
case "$PWD" in /run/mbl-sup.????????) ;; *)exit 16;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
[ -f /run/marble-hardware ]
p=/usr/libexec/marble-supervise
[ "$(findmnt -nro FSTYPE --target "$p")" = overlay ]
[ "$(grep -c 'exec ' "$p/run")" = 4 ]
# Both decisions must agree about the exact path and script name.
sed -e 's@exec /bin/sh "$root/$script"@echo "candidate:sh:$script";exit 0@' \
    -e 's@exec "$root/$script"@echo "candidate:exe:$script";exit 0@' \
    -e 's@exec /bin/sh "$legacy"@echo "original:sh:$legacy";exit 0@' \
    -e 's@exec "$legacy"@echo "original:exe:$legacy";exit 0@' "$p/run" > choice
if grep -qE 'exec[[:space:]]|systemctl|\bkill\b|eval|systemd-run|nsenter|insmod' choice;then exit 71;fi
sh -n choice
: > unavailable
for name in modem camera vibrator ims gnss;do
 case "$name" in
  modem) kind=exe;file=modem-start;;
  camera|vibrator) kind=sh;file=$name;;
  ims) kind=exe;file=start-official-ims.sh;;
  gnss) kind=exe;file=start-gnss.sh;;
 esac
 old=$(head -1 "$p/$name.sha256"|awk '{print $2}')
 [ "$(sh choice "$name")" = "candidate:$kind:$file" ] ||exit 72
 for bad in "$p/watcher" "$old" "$p/$file";do
  [ -f "$bad" ] && [ ! -L "$bad" ]
  mount --bind "$PWD/unavailable" "$bad"
  [ ! -s "$bad" ] && [ "$(stat -Lc %d:%i "$bad")" = "$(stat -Lc %d:%i "$PWD/unavailable")" ]
  [ "$(sh choice "$name" 2>notice)" = "original:$kind:$old" ]
  grep -Fqx "marble_supervision=fallback|role=$name|reason=provider-change" notice
  umount "$bad"
  [ "$(sh choice "$name")" = "candidate:$kind:$file" ]
 done
 echo "guard=$name|normal=1|reversions=3|restored=3"
done
if sh choice outside >/dev/null 2>&1;then exit 73;fi
echo 'invalid_role=rejected'
