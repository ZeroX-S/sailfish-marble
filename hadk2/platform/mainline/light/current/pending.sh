# One optional MCE service binding. No daemon reload or activation.
mode=SELECT_ACTION
case "$mode" in test|install|verify|remove) ;; *)exit 17;;esac
pkg=adaptation-marble-mce-display
header="$pkg-1.122.7-2.aarch64|2c2c89528272bbe6ed9bf48c037e1128f34931c7"
orig=54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3
new=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e
obj=/usr/lib64/marble-als/display.so
dest=/usr/lib64/mce/modules/display.so
cfg=/usr/lib/systemd/system/mce.service.d/98-marble-display.conf
qf='%{NEVRA}|%{SHA1HEADER}\n'
echo "90add40ee10646d448c267239a30541002109e71e16abf93a89a91d4d5f0c05c  $PROBE"|sha256sum -c -
rpm -K --nosignature "$PROBE"
[ "$(rpm -qp --qf "$qf" "$PROBE")" = "$header" ]
[ -z "$(rpm -qp --triggers "$PROBE")" ] && [ -z "$(rpm -qp --filetriggers "$PROBE")" ] ||exit 18
[ "$(rpm -qp --qf '[%{FILENAMES}\n]' "$PROBE"|sort)" = "$(printf '%s\n%s\n' "$cfg" "$obj"|sort)" ]
for file in "$cfg" "$obj";do
 dir=${file%/*}
 [ "$(readlink -f "$dir")" = "$dir" ] && [ "$(stat -c %u:%g:%a "$dir")" = 0:0:755 ] ||exit 19
done
for f in /run/systemd/system/mce.service.d/98-marble-display.conf /etc/systemd/system/mce.service.d/98-marble-display.conf;do
 [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 20
done
echo "rpm=$header|mode=$mode"
unchanged(){
 [ "$(local_owners)" = "$initial" ] && [ "$(pidof mce)" = 335 ] &&
 [ "$(systemctl show mce.service -p NRestarts --value)" = 0 ] &&
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state)" = 'ss "none" "normal"' ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_tklock_mode)" = 's "locked"' ] &&
 [ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_config o /system/osso/dsm/display/display_brightness)" = 'v i 95' ] &&
 [ "$(stat -Lc %d:%i "$dest")" = "$(stat -Lc %d:%i "/proc/335/root$dest")" ] &&
 awk -v f="$dest" -v i="$(stat -Lc %i "$dest")" '$6==f&&$5==i&&$2~/x/{found++} END{exit found!=1}' /proc/335/maps &&
 sha256sum -c - >/dev/null <<'BASE'
0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /proc/335/exe
75952acfab7ee45073b491775511756a33e68efb854f7c6dd87eecf867200f96  /usr/lib64/mce/modules/display.so
a0a4a97da2e99471960818bf0462947e126378b20774e038d1ae80b6abcc829d  /usr/libexec/marble-als/mce
ed017cf696473348f484c9fb6e67fdbe26d6c3a33de575b3a5352c01328e604b  /usr/lib/systemd/system/mce.service.d/99-marble-light.conf
BASE
}
db(){ taskset -c 0 nice -n 19 rpm "$@"; }
inventory(){
 db -qa --qf "$qf" > names && [ "$(wc -l <names)" = "$1" ] &&
 sort names > sorted && [ "$(sha256sum sorted |cut -c1-64)" = "$2" ]
}
absent(){
 [ ! -e "$obj" ] && [ ! -L "$obj" ] && [ ! -e "$cfg" ] && [ ! -L "$cfg" ] && inventory 799 "$orig"
}
installed(){
 [ "$(db -q --qf "$qf" "$pkg")" = "$header" ] && db -V --noscripts "$pkg" && inventory 800 "$new" &&
 [ -f "$obj" ] && [ ! -L "$obj" ] && [ -f "$cfg" ] && [ ! -L "$cfg" ] &&
 [ "$(stat -c %u:%g:%a "$obj")" = '0:0:755' ] && [ "$(stat -c %u:%g:%a "$cfg")" = '0:0:644' ] &&
 grep -Fxq "BindReadOnlyPaths=-$obj:$dest" "$cfg" &&
 sha256sum -c - <<'NEW'
cf66b2a0dec88b72131f7ac84cf0fdc25af8aca3a402170bb2192b909591bcb8  /usr/lib64/marble-als/display.so
19c6a08aca4757ce259c811915a79c380e0ee4f8a9b74d78f95fa08ada4d4577  /usr/lib/systemd/system/mce.service.d/98-marble-display.conf
NEW
}
rollback(){
 [ "$(db -q --qf "$qf" "$pkg")" = "$header" ] && db -e --notriggers --test "$pkg" &&
 db -e --notriggers "$pkg" && absent
}
recover(){
 failed=$?
 trap - EXIT HUP INT TERM
 if ! absent;then rollback ||failed=94;fi
 echo "recovery=$failed"
 done_test "$failed"
}
unchanged ||exit 21
db -V --noscripts mce adaptation-marble-sensorfw-als adaptation-marble-mce-memory adaptation-marble-service-watch
tr '\000' '\n' </sys/class/backlight/ae94000.dsi.0/device/of_node/compatible|grep -Fxq xiaomi,marble-m16t-36-0d-0b
case "$mode" in
 test|install)
  absent ||exit 22
  db -i --test --notriggers "$PROBE"
  echo "preflight=ok|before=799|sha=$orig|panel=0b|mce=335|brightness=95"
  [ "$mode" = install ] ||exit 0
  unchanged ||exit 23
  trap recover EXIT
  db -i --notriggers "$PROBE"
  installed && unchanged && db -e --notriggers --test "$pkg" ||exit 24
  trap done_test EXIT
  echo "installed=800|sha=$new|removal_simulated=1|reload=0|activation=0"
  ;;
 verify)
  installed && unchanged && db -e --notriggers --test "$pkg" ||exit 25
  echo "verified=800|sha=$new|pending=1|brightness=95|mce=335"
  ;;
 remove)
  installed && unchanged && rollback && unchanged ||exit 26
  echo "restored=799|sha=$orig"
  ;;
esac
