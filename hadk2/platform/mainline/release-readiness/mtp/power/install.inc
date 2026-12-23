#!/bin/sh
# Embedded in the private supply test only. No changes to the production RPM root.
set -eu
p=adaptation-marble-usb-modes
unit=/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
exe=/usr/libexec/marble-usb/usb_moded
[ ! -e "$unit" ] && [ ! -e "$exe" ] && [ ! -L "$unit" ] && [ ! -L "$exe" ]
[ "$(df -Pk /run |awk 'END{print $4}')" -gt 650000 ]
[ "$PWD" = "$base" ] && [ "$(findmnt -nr -o FSTYPE --target "$PROBE")" = tmpfs ]
echo 'BUNDLE_DIGEST  '"$PROBE" |sha256sum -c -
tar -xf "$PROBE" v1.rpm v2.rpm
sha256sum -c - <<'HASH'
a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca  v1.rpm
3e81c2ff38bfcf62560913afd438b94688e278511ba44db30087b8ebcf439da5  v2.rpm
HASH
for rev in 1 2;do
 file=v$rev.rpm
 rpm -K --nosignature "$file"
 [ "$(rpm -qp --qf '%{NEVRA}' "$file")" = "$p-0.86.0+mer71-$rev.aarch64" ]
 [ -z "$(rpm -qp --scripts "$file")" ] && [ -z "$(rpm -qp --triggers "$file")" ] || exit 71
 rpm -qpl "$file" | sort > "v$rev.files"
 rpm -qp --requires "$file" |sort >"v$rev.deps"
done
cmp v1.files v2.files
[ "$(wc -l <v1.files)" = 6 ] && [ "$(wc -l <v2.files)" = 6 ]
[ "$(grep -Fxc 'rtld(GNU_HASH)' v1.deps)" = 1 ]
grep -Fvx 'rtld(GNU_HASH)' v1.deps |cmp - v2.deps
echo 'dependency_delta=rtld(GNU_HASH)|old=gnu|new=sysv+gnu'
echo 'package_scope=matched|files=6|versions=1,2|scriptlets=0|triggers=0'
viewroot=$base/transaction
mkdir -p "$viewroot/var/lib/rpm"
qf='%{NEVRA}|%{SHA1HEADER}\n'
db(){
 [ "$viewroot" = "$base/transaction" ] && [ "$(readlink -f "$viewroot")" = "$viewroot" ] || exit 72
 [ "$(findmnt -nr -o FSTYPE --target "$viewroot")" = tmpfs ] || exit 73
 case "$1" in
 -qa|-q|-V) ;;
 -i|-U|-e)set -- "$@" --noscripts --notriggers;;
 *) exit 74;;
 esac
 "$bb" timeout -k 2 15 rpm --root "$viewroot" --dbpath /var/lib/rpm "$@"
}
rpm -qa --qf "$qf" |sort > system_before
[ "$(wc -l < system_before)" = 795 ]
rpmdb --exportdb > exported
rpmdb --root "$viewroot" --dbpath /var/lib/rpm --importdb < exported
db -qa --qf "$qf" |sort|cmp - system_before
present(){
 rev=$1
 [ "$(db -q --qf '%{NEVRA}' "$p")" = "$p-0.86.0+mer71-$rev.aarch64" ]
 db -V --noscripts "$p"
 [ ! -L "$viewroot$exe" ] && [ ! -L "$viewroot$unit" ]
 [ -x "$viewroot$exe" ]
 case "$rev" in
  1)want=d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b;;
  2)want=ee4aed74d080dc5cfc0367de12bea10e035d95263f0f26ca658802eeff577432;;
 esac
 [ "$(sha256sum "$viewroot$exe"|cut -c1-64)" = "$want" ]
 grep '^ExecStart=/' "$viewroot$unit" |sed 's|/usr/libexec/marble-usb/usb_moded|/usr/sbin/usb_moded|' > start
 grep '^ExecStart=/' /usr/lib/systemd/system/usb-moded.service |cmp - start
 db -qa --qf "$qf"|sort >current
 grep -v "^$p-" current |cmp - system_before
 [ "$(wc -l <current)" = 796 ]
 (cd "$viewroot";while read -r f;do if [ ! -d ".$f" ];then sha256sum ".$f";fi;done < "$base/v$rev.files") > installed
 [ "$(wc -l < installed)" = 4 ]
 if [ -e "rev$rev.orig" ];then cmp "rev$rev.orig" installed; cmp "rev$rev.db" current
 else cp installed "rev$rev.orig";cp current "rev$rev.db";fi
 echo "verified_revision=$rev|files=4|headers=796|program=$want"
}
erase(){
 db -e --test "$p"
 db -e "$p"
 db -qa --qf "$qf" |sort|cmp - system_before
 while read -r file;do [ ! -e "$viewroot$file" ] && [ ! -L "$viewroot$file" ] ||exit 78;done < v2.files
 echo 'uninstalled=verified|headers=795|files_remaining=0'
}
db -i --test v2.rpm
db -i v2.rpm
present 2
erase
db -i --test v1.rpm
db -i v1.rpm
present 1
db -U --test v2.rpm
db -U v2.rpm
present 2
cp "$viewroot$exe" incoming

