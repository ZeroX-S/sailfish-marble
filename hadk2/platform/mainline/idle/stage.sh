#!/bin/sh
# Test/prepare only the two unoccupied files, without restarting services or
# changing the running route policy. The running service is checked throughout.
set -eu
mode=STAGE_SELECTION
case "$mode" in trial|stage|undo) ;;*)exit 32;; esac
release=adaptation-marble-ims-events-0.1-1.aarch64
header=48eb0ead3239eaa7bf74e351e90461455098215c
file_pin=bff44e969a810bea37b02086be6d045ef9bbc2184bac497b7e1ea958d9553046
unit_pin=e7844fb213e7e3033826d7d1d3d5254643cf88f9d1605726cfd5ef38fd55748b
old_image=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3
initial_hash=$(image_hash)
[ "$start" = 'policy_pid=13640|ticks=4351' ]
if [ "$mode" = undo ];then
 [ "$initial_hash" = 9dc2267040a7369a6136a379f3b88f84cef864481ddd6d05d49334ebe9cdbc21 ]
 [ "$(system_status "$unit" DropInPaths)" = "$drop" ]
 tr '\000' '\n' </proc/13640/cmdline |grep -Fxq "$stock"
else
 [ -z "$(system_status "$unit" DropInPaths)" ]
fi
[ "$(system_status "$unit" FragmentPath)" = "/etc/systemd/system/$unit" ]
[ "$(system_status "$unit" CanReload)" = no ]
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(findmnt -nro TARGET --target /usr/libexec)" = / ]
for sub in /usr/libexec /usr/lib/systemd/system;do
 [ "$(readlink -f "$sub")" = "$sub" ] && [ -d "$sub" ] && [ ! -L "$sub" ]
done
for sub in "/etc/systemd/system/$unit.d" "/run/systemd/system/$unit.d";do
 [ ! -e "$sub" ] && [ ! -L "$sub" ]
done
active_check(){
 [ "$before" = "$(services)" ] && [ "$start" = "$(policy)" ] && [ "$snapshot" = "$(covered)" ]
}
verify_root(){
 prefix=$1
 for p in "$target" "$drop";do
    [ -f "$prefix$p" ] && [ ! -L "$prefix$p" ] && [ "$(readlink -f "$prefix$p")" = "$prefix$p" ] ||return 1
 done
 [ "$(stat -c %u:%g:%a:%h "$prefix$target")" = 0:0:755:1 ] && [ "$(stat -c %u:%g:%a:%h "$prefix$drop")" = 0:0:644:1 ] ||return 1
 echo "$file_pin  $prefix$target
$unit_pin  $prefix$drop" |"$bb" sha256sum -s -c -
}
empty_check(){
 for p in "${target%/*}" "${drop%/*}";do [ ! -e "$p" ] && [ ! -L "$p" ] ||return 1;done
}
normal(){
 [ "$(rpm -q --qf '%{NEVRA}|%{SHA1HEADER}' "$pkg")" = "$release|$header" ] &&
 rpm -V --noscripts "$pkg" && verify_root ''
}
if [ "$mode" = undo ];then
 normal
else
 [ "$initial_hash" = "$old_image" ]
 empty_check
 if rpm -q "$pkg" >/dev/null;then exit 37;fi
fi
w=$(mktemp -d /run/marble-ims-pkg.XXXXXXXX)
case "$w" in /run/marble-ims-pkg.????????) ;;*)exit 39;;esac
cd "$w"
committing=0
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$committing" = 1 ];then
   if normal && active_check;then
      rpm -e --test --noscripts --notriggers "$pkg" &&
      rpm -e --noscripts --notriggers "$pkg" && empty_check ||rc=78
   fi
   [ "$(image_hash)" = "$old_image" ] ||rc=79
 fi
 cd /
 rm -rf "$w"
 [ ! -e "$w" ] && active_check ||rc=80
 echo "cleanup=$rc|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|boot_id=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 91' INT TERM HUP
base64 -d > events.rpm <<'PACKAGE'
BASE64_RPM
PACKAGE
echo 'a86b2e02159ce1397298702acec4ef6a82e2c6bdcc26d73c2111b444a416daca  events.rpm'|sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' events.rpm)" = "$release|$header" ]
[ -z "$(rpm -qp --scripts events.rpm)" ] && [ -z "$(rpm -qp --filetriggers events.rpm)" ] && [ -z "$(rpm -qp --triggers events.rpm)" ]
echo "candidate=$release|header=$header|mode=$mode"
if [ "$mode" = trial ];then
 [ "$(findmnt -nro FSTYPE --target "$w")" = tmpfs ]
 mkdir -p "$w/test/var/lib/rpm"
 root=$w/test
 "$bb" timeout -k 2 18 taskset -c 0 nice -n 19 rpmdb --exportdb > copy
 "$bb" timeout -k 2 19 taskset -c 0 nice -n 19 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb <copy
 db(){
  [ "$PWD" = "$w" ] && [ "$(readlink -f "$root")" = "$w/test" ]
  "$bb" timeout -k 2 20 taskset -c 0 nice -n 19 rpm --root "$root" --dbpath /var/lib/rpm "$@"
 }
 db -i --test --noscripts --notriggers events.rpm
 db -i --noscripts --notriggers events.rpm
 verify_root "$root"
 db -V --noscripts "$pkg"
 [ "$(db -qa|wc -l)" = 796 ]
 db -e --test --noscripts --notriggers "$pkg"
 db -e --noscripts --notriggers "$pkg"
 [ ! -e "$root$target" ] && [ ! -e "$root$drop" ]
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum > restored
 [ "$(cut -c1-64 restored)" = "$old_image" ]
 echo 'private=pass|from=795|to=796|rollback=795|service_reloaded=0'
 rpm -i --test --noscripts --notriggers events.rpm
 [ "$initial_hash" = "$(image_hash)" ] && empty_check && active_check
 echo 'preflight=passed|production_changes=0'
elif [ "$mode" = stage ];then
 rpm -i --test --noscripts --notriggers events.rpm
 active_check
 committing=1
 rpm -i --noscripts --notriggers events.rpm
 normal
 [ "$(rpm -qa |wc -l)" = 796 ]
 [ "$(rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' |grep -v "^$release|" |sort|sha256sum|cut -d' ' -f1)" = "$old_image" ]
 rpm -e --test --noscripts --notriggers "$pkg"
 active_check
 [ -z "$(system_status "$unit" DropInPaths)" ]
 echo "staged=$(image_hash)|service_reloaded=0|active=stock|remove_test=passed"
 committing=0
else
 active_check
 rpm -e --test --noscripts --notriggers "$pkg"
 rpm -e --noscripts --notriggers "$pkg"
 empty_check
 [ "$(image_hash)" = "$old_image" ]
 systemctl daemon-reload
 [ -z "$(system_status "$unit" DropInPaths)" ]
 echo 'staged=removed|service_restarted=0|active=stock'
fi
