#!/bin/sh
# Sourced only inside isolate.sh. Keep the complete installation underneath
# two discardable layers. Never operate on the host RPM DB or start a service.
set -eu
[ "$$" = 1 ] && [ "$mode" = combined ] && [ "$PWD" = "$base" ]
[ "$r" = "$w/tool/target" ] && [ "$(findmnt -nr -o TARGET --target "$r")" = "$w" ]
[ "$(findmnt -nr -o FSTYPE --mountpoint "$w")" = tmpfs ]
[ ! -e "$r/proc/1" ] && [ ! -e "$r/run/systemd" ] && [ ! -e "$r/dev/block" ]
[ -z "$(find "$base/previous" ! -type f ! -type d -print -quit)" ]
mkdir "$tool/previous"
mount --bind "$base/previous" "$tool/previous"
mount -o remount,bind,ro,nodev,nosuid,noexec "$tool/previous"
(
 cd "$tool/previous"
 "$bb" sha256sum -s -c "$base/previous.sha256"
)
temperature=adaptation-marble-dsme-temperature
als=adaptation-marble-sensorfw-als
usb=adaptation-marble-usb-modes
rules=adaptation-marble-init-policy
readonly_source(){
 [ -z "$(awk -v x="$r/" 'index($5,x)==1{print}' /proc/self/mountinfo)" ]
 mkdir -m700 "$w/$1" "$w/$1-upper" "$w/$1-work"
 mount --bind "$r" "$w/$1"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$w/$1"
 mount -t overlay -o "lowerdir=$w/$1,upperdir=$w/$1-upper,workdir=$w/$1-work,nosuid,nodev" overlay "$r"
 depth=$(awk -v x="$r" '$5==x{if($(NF-2)!="overlay")bad=1;n++} END{if(bad)exit 1;print n+0}' /proc/self/mountinfo)
 top=$(findmnt -nr -o FS-OPTIONS --target "$r")
 echo "layer=$1|depth=$depth|matches=$(findmnt -nr -o FSTYPE --mountpoint "$r"|wc -l)"
 case "$1:$depth" in newer:1|earlier:2) ;;*)exit 75;;esac
 case ",$top," in *",upperdir=$w/$1-upper,"*) ;; *) echo 'unexpected_upper=1';exit 76;;esac
 devices "$r"
}
drop_layer(){
 for f in proc run dev sys;do umount -R "$r/$f";done
 [ -z "$(awk -v x="$r/" 'index($5,x)==1{print}' /proc/self/mountinfo)" ]
 umount "$r"
 umount "$w/$1"
 echo "discarded=$1"
}
probe_state(){
 label=$1
 file=$2
 db -qa --qf "$qf" > "$o/db-full"
 sort "$o/db-full" > "$o/$label.headers"
 cmp "$o/$label.headers" "$base/$file.tsv" ||exit 71
 (cd "$r"; "$bb" sha256sum -s -c "$base/$file.digests") ||exit 72
 if [ "$file" = previous ];then
    [ ! -e "$r/usr/share/marble-init-policy" ] && [ ! -e "$r/usr/libexec/marble-policy-launch" ]
    [ ! -e "$r/usr/lib/systemd/system/droid-hal-init.service.d/zzz-marble-hardware-policy.conf" ]
    db -V "$temperature" "$als" "$usb" >"$o/$label.verify"
 else
    db -V "$temperature" "$als" "$usb" "$rules" >"$o/$label.verify"
 fi
 [ ! -s "$o/$label.verify" ] && [ ! -e "$r/run/marble-hardware" ]
 [ -z "$(find "$r/etc" \( -name '*.rpmsave' -o -name '*.rpmnew' \) -print -quit)" ]
 printf '\n'
 echo "tree=$label|headers=$(wc -l < "$o/$label.headers")|sha=$(sha256sum "$o/$label.headers"|cut -d' ' -f1)|files=$(wc -l < "$base/$file.digests")|rpm_verify=0"
}
new_packages=$(cat "$base/update.lst")
old_packages="/previous/$temperature.rpm /previous/$als.rpm /previous/$usb.rpm"
readonly_source newer
probe_state initial installed
db -U --test --oldpackage "/previous/$temperature.rpm"
rc=0
db -U --oldpackage "/previous/$temperature.rpm" > "$o/old-pre.log" 2>&1 ||rc=$?
echo "direct_downgrade=$rc"
head -20 "$o/old-pre.log"
[ "$rc" -gt 0 ] && grep -q 'modules.conf: FAILED' "$o/old-pre.log" ||exit 73
probe_state rejected installed
cooldown rejected
# Only within this throw-away, inactive layer. No --nodeps or script bypass.
db -e --test "$rules" "$temperature"
db -e "$rules" "$temperature"
[ ! -e "$r/etc/dsme/modules.conf" ] && [ ! -e "$r/usr/share/marble-init-policy" ] ||exit 74
db -U --test --oldpackage $old_packages
db -U --oldpackage $old_packages
probe_state reference previous
for f in proc run dev sys;do umount -R "$r/$f";done
cooldown reference
readonly_source earlier
db -U --test $new_packages
db -U $new_packages
probe_state upgraded installed
(cd "$r"; "$bb" sha256sum -s -c "$base/before.sha256")
cooldown upgraded
# Discard the entire upgrade layer instead of relying on old %pre scriptlets
# to accept later configurations. Re-check the earlier complete root in place.
drop_layer earlier
probe_state rolled-back previous
devices "$r"
drop_layer newer
probe_state retained installed
umount "$tool/previous"
echo 'root_roundtrip=verified|old=796|new=797|layers_discarded=2|production_transaction=0'
