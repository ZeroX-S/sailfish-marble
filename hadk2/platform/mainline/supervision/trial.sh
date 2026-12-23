# Verify installation in RAM and run only the supervision sections.
[ "$(findmnt -nro FSTYPE --target "$d")" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 600000 ]
[ ! -e /usr/libexec/marble-supervise ] && [ ! -L /usr/libexec/marble-supervise ] ||exit 11
echo "ARCHIVE  $PROBE"|sha256sum -c -
tar -xf "$PROBE"
echo 'RECEIPT  manifest'|sha256sum -c -
sha256sum -c manifest
rpm -K --nosignature watch.rpm
pkg=adaptation-marble-service-watch
[ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' watch.rpm)" = "$pkg-0.1-1.aarch64|06aaf92cb694674924254ddaade10a61d25fe93a" ]
[ -z "$(rpm -qp --scripts watch.rpm)" ] && [ -z "$(rpm -qp --triggers watch.rpm)" ] && [ -z "$(rpm -qp --filetriggers watch.rpm)" ]
rpm -qpl watch.rpm |sort > actual
cmp actual layout
rpm -i --test --noscripts --notriggers watch.rpm
while read -r dest;do [ ! -e "$dest" ] && [ ! -L "$dest" ] ||exit 12;done <layout
qf='%{NEVRA}|%{SHA1HEADER}\n'
rpm -qa --qf "$qf" |sort > live
echo '87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965  live' |sha256sum -c -
mkdir -p root/var/lib/rpm lower
rpmdb --exportdb > backup
rpmdb --root "$d/root" --dbpath /var/lib/rpm --importdb < backup
db(){
 [ "$d" = "$PWD" ] && [ "$(readlink -f "$d/root")" = "$d/root" ] && [ "$(findmnt -nro FSTYPE --target "$d/root")" = tmpfs ] ||exit 14
 "$bb" timeout -k 2 13 taskset -c 0 nice -n 19 rpm --root "$d/root" --dbpath /var/lib/rpm "$@"
}
db -qa --qf "$qf"|sort|cmp - live
db -i --noscripts --notriggers watch.rpm
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort > added
[ "$(wc -l <added)" = 799 ]
grep -v "^$pkg-" added|cmp - live
echo "stage=$(sha256sum added|cut -c1-64)|paths=$(wc -l <layout)"
rc=0
"$bb" timeout -k 1 45 taskset -c 0 nice -n 19 unshare -m --propagation private sh -eu namespace.sh ||rc=$?
db -e --test --noscripts --notriggers "$pkg"
db -e --noscripts --notriggers "$pkg"
db -qa --qf "$qf"|sort|cmp - live
while read -r dest;do [ ! -e "$d/root$dest" ] && [ ! -e "$dest" ] ||exit 22;done < layout
rpm -qa --qf "$qf"|sort|cmp - live
echo "restored=798|actual_install=0|tests=$rc"
[ "$rc" = 0 ] ||exit "$rc"
