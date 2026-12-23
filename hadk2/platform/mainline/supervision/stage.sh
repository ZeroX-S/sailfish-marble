# Only install/remove the separate no-scriptlet package for the next normal
# service start. No daemon reload, unit commands, hardware or network changes.
mode=CHOOSE_MODE
case "$mode" in check|stage|undo|verify) ;;*)exit 31;;esac
bb=/usr/libexec/marble-official/busybox
pkg=adaptation-marble-service-watch
header=$pkg-0.1-1.aarch64'|06aaf92cb694674924254ddaade10a61d25fe93a'
baseline=87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965
target=54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3
p=/usr/libexec/marble-supervise
[ "$(readlink -f /usr/libexec)" = /usr/libexec ] && [ "$(readlink -f /usr/lib/systemd/system)" = /usr/lib/systemd/system ] ||exit 32
[ "$(cat /sys/class/remoteproc/remoteproc2/state)" = running ]
[ "$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state)" = 'ss "none" "normal"' ]
echo "264027523efee88a62d72be9a7e22ff2cb26df2cca0481a7b571c160b8e443e2  $PROBE" |sha256sum -c -
rpm -K --nosignature "$PROBE"
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' "$PROBE")" = "$header" ]
[ -z "$(rpm -qp --scripts "$PROBE")" ] && [ -z "$(rpm -qp --triggers "$PROBE")" ] && [ -z "$(rpm -qp --filetriggers "$PROBE")" ] ||exit 33
echo "candidate=$header|mode=$mode"
cat > layout <<'FILELIST'
EXPECTED_PATHS
FILELIST
rpm -qpl "$PROBE" |sort|cmp - layout
[ "$(wc -l <layout)" = 20 ]
while read -r f;do
 case "$f" in
  /usr/lib/systemd/system/*.service.d/85-marble-watch.conf) [ ! -L "${f%/*}" ] ||exit 34;;
  /usr/libexec/marble-supervise|/usr/libexec/marble-supervise/*) ;;
  *)exit 35;;
 esac
done <layout
cat > original <<'PIN'
EXPECTED_ORIGINAL
PIN
sha256sum -c original
snapshot(){
 for name in marble-halium-modem marble-halium-camera marble-halium-vibrator marble-official-ims marble-official-gnss;do
  u=$name.service
  for dir in /etc/systemd/system /run/systemd/system;do
   flag=$dir/$u.d/85-marble-watch.conf
   [ ! -e "$flag" ] && [ ! -L "$flag" ] ||return 1
  done
  pid=$(systemctl show "$u" -p MainPID --value)
  [ "$pid" -gt 1 ] && [ "$(systemctl show "$u" -p FragmentPath --value)" = "/etc/systemd/system/$u" ] ||return 1
  cmd=$(systemctl show "$u" -p ExecStart --value)
  case "$cmd" in *marble-supervise*)return 1;;*marble-official/*) ;;*)return 1;;esac
  echo "legacy=$name|pid=$pid|ticks=$(awk '{print $22}' "/proc/$pid/stat")"
 done
}
unchanged(){
 now=$(snapshot) && [ "$saved" = "$now" ] && [ "$(local_owners)" = "$initial" ]
}
fingerprint(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64; }
absent(){
 while read -r f;do [ ! -e "$f" ] && [ ! -L "$f" ] ||return 1;done <layout
 [ "$(fingerprint)" = "$baseline" ]
}
installed(){
 [ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$pkg")" = "$header" ] && rpm -V --noscripts "$pkg" && [ "$(fingerprint)" = "$target" ] ||return 1
 [ "$(stat -Lc %u:%g:%a "$p")" = '0:0:755' ] && [ ! -L "$p" ] ||return 1
 [ "$(find "$p" -mindepth 1|wc -l)" = 14 ] ||return 1
 for role in modem camera vibrator ims gnss;do
  "$bb" sha256sum -s -c "$p/$role.sha256" ||return 1
 done
 sha256sum -c original >/dev/null
}
remove(){
 taskset -c 0 nice -n 19 rpm -e --test --noscripts --notriggers "$pkg" &&
 taskset -c 0 nice -n 19 rpm -e --noscripts --notriggers "$pkg" && absent
}
saved=$(snapshot)
echo "$saved"
case "$mode" in
 check|stage)
  absent
  rpm -i --test --noscripts --notriggers "$PROBE"
  unchanged ||exit 36
  echo 'preflight=pass|legacy=5|reload=0|activation=0'
  [ "$mode" = stage ] ||exit 0
  recover(){
   failure=$?
   trap - EXIT INT HUP TERM
   if [ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$pkg" 2>/dev/null ||:)" = "$header" ];then
     remove ||failure=91
   fi
   absent ||failure=92
   echo "staging_reverted=$failure"
   done_test "$failure"
  }
  trap recover EXIT
  taskset -c 0 nice -n 19 rpm -i --noscripts --notriggers "$PROBE"
  installed ||exit 37
  unchanged ||exit 38
  rpm -e --test --noscripts --notriggers "$pkg"
  trap done_test EXIT
  echo "staged=$target|activation=0|legacy=5|rollback_test=1"
  ;;
 verify)
  installed ||exit 39
  rpm -e --test --noscripts --notriggers "$pkg"
  unchanged ||exit 40
  echo 'status=ready|pending=5|reload=0';;
 undo)
  installed && unchanged && remove && unchanged ||exit 41
  echo "removed=$baseline|reload=0|legacy=5";;
esac
