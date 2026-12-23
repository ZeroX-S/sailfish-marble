# At this point the whole tarball and each individual RPM have matched
# pinned hashes, and all commands have an exit trap for the scratch area.
action=QT_ACTION
names='qt5-qtsensors-plugin-sensorfw adaptation-marble-sensorfw-als adaptation-marble-sensor-inventory'
oldset=45baf6ed569125dd238d64801dd1c88a5170a532ee7ef79ad513793519cb63f1
newset=87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965
orig=a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820
fixed=d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee
plugin=/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
getall(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum|cut -c1-64; }
rpmset(){ taskset -c 0 nice -n 19 rpm -U --notriggers "$@"; }
current(){
 rpm -V --noscripts $names &&
 [ "$(getall)" = "$1" ] &&
 [ "$(sha256sum "$plugin"|cut -c1-64)" = "$2" ] &&
 [ "$(stat -c %u:%g:%a:%h "$plugin")" = 0:0:755:1 ] &&
 [ "$before" = "$(identities)" ]
}
retained(){
 for name in lipstick jolla-camera;do
  pid=$(pidof "$name" ||:)
  if [ -n "$pid" ] && [ -r "/proc/$pid/maps" ];then
    awk -v n="$name" -v p="$plugin" '$2~/x/ && $6==p{print "existing="n"|pid="pid"|inode="$5}' pid="$pid" "/proc/$pid/maps"
  fi
 done
}
[ "$(readlink -f "$plugin")" = "$plugin" ] && [ ! -L "$plugin" ] ||exit 15
[ "$(df -Pk /usr|awk 'END{print $4}')" -gt 150000 ]
for g in old new;do
 rpm -K --nosignature "$g"/*.rpm
 rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}\n' "$g"/*.rpm |sort >"$g.list"
 cat "$g.list"
 rpm -qp --qf '[%{FILENAMES}|%{FILEMODES:octal}|%{FILELINKTOS}\n]' "$g"/*.rpm |sort >"$g.layout"
 rpm -qp --qf '[%{FILENAMES}|%{FILEDIGESTS}\n]' "$g"/*.rpm |sort |grep -Fv "$plugin|" >"$g.others"
 [ -z "$(rpm -qp --triggers "$g"/*.rpm)" ] && [ -z "$(rpm -qp --filetriggers "$g"/*.rpm)" ] ||exit 16
done
cmp old.layout new.layout
cmp old.others new.others
[ "$(wc -l < new.layout)" = 13 ] && [ "$(wc -l < new.others)" = 12 ] ||exit 18
pending=0
abort(){
 result=$?
 trap - EXIT HUP INT TERM
 if [ "$pending" = 1 ];then
  if [ "$(getall)" = "$newset" ];then
   rpmset --test --oldpackage old/*.rpm && rpmset --oldpackage old/*.rpm ||result=91
  fi
  [ "$(getall)" = "$oldset" ] && rpm -V --noscripts $names ||result=92
  echo "automatic_restore=$result|set=$(getall)"
 fi
 finish "$result"
}
trap abort EXIT
chmod 755 client.sh
retained > previous
cat previous
case "$action" in
 apply)
  current "$oldset" "$orig" ||exit 30
  rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' $names|sort|cmp - old.list
  rpmset --test new/*.rpm
  echo 'initial=stock|preflight=passed|paths=13|changed_payload=1'
  [ "$before" = "$(identities)" ]
  pending=1
  rpmset new/*.rpm
  current "$newset" "$fixed" ||exit 31
  rpmset --oldpackage --test old/*.rpm
  rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' $names|sort|cmp - new.list
  ;;
 live)
  current "$newset" "$fixed" ||exit 32
  rpmset --oldpackage --test old/*.rpm;;
 restore)
  current "$newset" "$fixed" ||exit 33
  rpmset --test --oldpackage old/*.rpm
  rpmset --oldpackage old/*.rpm
  current "$oldset" "$orig" ||exit 34
  echo "reverted=stock|set=$(getall)"
  exit 0;;
 *)exit 35;;
esac
"$bb" timeout -k 2 19 taskset -c 0 nice -n 19 sh client.sh live
current "$newset" "$fixed" ||exit 36
retained > now
cat now
cmp previous now
[ "$(ssu-sysinfo -f|grep -cx Feature_LightSensor)" = 1 ]
echo "qt_default=pass|action=$action|verified=3|rollback=simulated|disk_inode=$(stat -c %i "$plugin")|set=$(getall)"
pending=0
