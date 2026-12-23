#!/bin/sh
# Check, upgrade or roll back one unloaded MCE module. Never restart MCE.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
mode=${ACTION:-check}
case "$mode" in check|install|rollback) ;; *)exit 2;;esac
n=adaptation-marble-mce-memory
old=$n-0.1-1.aarch64
new=$n-0.1-2.aarch64
mod=/usr/lib64/mce/modules/marble-mempsi.so
ini=/etc/mce/93-marble-memory.ini
h1=e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640
h2=93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c
q1=aaddd1fd08b5eb99d5b37586b300e3700fac1a1c
q2=75bd3d61fc71463f2265d230941daa219ff7fa98
bb=/usr/libexec/marble-official/busybox
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|action=$mode"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(systemctl --failed --no-legend --no-pager|wc -l)" -eq 0 ]
[ "$(df -Pk /|awk 'END{print $4}')" -gt 500000 ]
echo "90b11f2d30c829adef828a56e71c2644731e927b75d95da38493fbf330df990d  $PROBE" |sha256sum -c -
current(){
 cat /proc/sys/kernel/random/boot_id
 for p in mce dsme-server sensorfwd lipstick pulseaudio;do pidof "$p" ||return 1;done
 systemctl show marble-halium-camera -p MainPID -p NRestarts
}
unloaded(){
 pid=$(pidof mce)
 [ "$(sha256sum /proc/"$pid"/exe|cut -d' ' -f1)" = 0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e ] ||return 1
 awk '/marble-mempsi[.]so/{found=1} END{exit found?1:0}' "/proc/$pid/maps"
}
validate(){
 [ "$(rpm -q --qf '%{NEVRA} %{SHA1HEADER}' "$n")" = "$1 $2" ] ||return 1
 rpm -V --noscripts "$n" mce ||return 1
 [ "$(rpm -qf --qf '%{NAME}' "$mod")" = "$n" ] && [ "$(rpm -qf --qf '%{NAME}' "$ini")" = "$n" ] ||return 1
 [ "$(sha256sum "$mod"|cut -d' ' -f1)" = "$3" ] ||return 1
 echo "87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b  $ini"|sha256sum -c -
}
unloaded
initial=$(current)
if [ "$mode" = rollback ];then
 from=$new;src=$q2;prev=$h2;to=$old;dst=$q1;next=$h1
else
 from=$old;src=$q1;prev=$h1;to=$new;dst=$q2;next=$h2
fi
validate "$from" "$src" "$prev"
w=$(mktemp -d /run/marble-memory-update.XXXXXXXX)
echo "run=${w##*/}|before=$from|mce=$(pidof mce)"
changed=0
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$changed" = 1 ];then
   if ! validate "$from" "$src" "$prev";then
    echo 'restore=begin'
    if [ "$(rpm -q "$n")" = "$to" ] && unloaded &&
       rpm -U --oldpackage --test "$w/$from.rpm" &&
       "$bb" timeout -k 3 30 rpm -U --oldpackage "$w/$from.rpm" && validate "$from" "$src" "$prev";then
       echo 'restore=pass'
    else echo 'restore=failed';rc=90;fi
   fi
 fi
 cd /
 rm -rf -- "$w" ||rc=91
 [ "$initial" = "$(current)" ] || rc=92
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c - <<'SUM'
2b5051ac1af0f13d99546c614f241a42948a7021e853b90f3cb5c16a7e1fed1f  adaptation-marble-mce-memory-0.1-1.aarch64.rpm
28dd5acdd5bf725f121e5c3222532db36a07ddc38b3857a0d8bbfad3626dcee6  adaptation-marble-mce-memory-0.1-2.aarch64.rpm
SUM
for f in "$old" "$new";do
 rpm -K --nosignature "$f.rpm"
 [ "$(rpm -qp --qf '%{NEVRA}' "$f.rpm")" = "$f" ]
 [ "$(rpm -qpl "$f.rpm"|sort)" = "$(printf '%s\n' "$ini" "$mod")" ]
 [ -z "$(rpm -qp --triggers "$f.rpm")" ]
 [ "$(rpm -qp --qf '%{POSTIN}|%{PREUN}|%{POSTUN}|%{POSTTRANS}' "$f.rpm")" = '(none)|(none)|(none)|(none)' ]
 rpm -qp --qf '%{PREIN}\n' "$f.rpm" > "$f.pre"
done
cmp "$old.pre" "$new.pre"
/bin/sh "$new.pre" 2
inventory(){ rpm -qa --qf '%{NAME} %{NEVRA} %{SHA1HEADER}\n'|sort; }
inventory > before
grep -v "^$n " before > base
mkdir -p "$w/temp/var/lib/rpm"
rpmdb --exportdb > db
rpmdb --root "$w/temp" --dbpath /var/lib/rpm --importdb <db
trial(){
 [ "$PWD" = "$w" ] && [ -d "$w/temp" ] && [ ! -L "$w/temp" ] ||exit 61
 case "$1" in -U) set -- "$@" --noscripts --notriggers;;-q|-V) ;;*)exit 62;;esac
 "$bb" timeout -k 1 20 rpm --root "$w/temp" --dbpath /var/lib/rpm "$@"
}
trial -U --replacepkgs "$from.rpm"
for pkg in "$to" "$from";do
 trial -U --test --oldpackage "$pkg.rpm"
 trial -U --oldpackage "$pkg.rpm"
 trial -V --noscripts "$n"
 [ "$(trial -q "$n")" = "$pkg" ]
 echo "test_root=$pkg|verify=pass"
done
rpm -U --oldpackage --test "$to.rpm"
echo 'production_simulation=pass'
if [ "$mode" != check ];then
 unloaded
 validate "$from" "$src" "$prev"
 [ "$initial" = "$(current)" ]
 changed=1
 "$bb" timeout -k 3 30 rpm -U --oldpackage "$to.rpm"
 validate "$to" "$dst" "$next"
 rpm -U --oldpackage --test "$from.rpm"
 inventory > after
 grep -v "^$n " after > base-after
 cmp base base-after
 [ "$(wc -l < before)" -eq "$(wc -l < after)" ]
 [ "$initial" = "$(current)" ]
 unloaded
 echo "after=$to|only_package_changed=1|reverse_simulation=pass|service_activation=pending"
 changed=0
fi
echo "sailfish_test=ready|run=${w##*/}|mode=$mode|mce=$(pidof mce)|unloaded=1"
