# Sourced in the guarded /run fixture only. All transactions target a private RPM root.
pkg=adaptation-marble-gallery-preview
private=/usr/lib64/marble-gallery
lib=libnemothumbnailer-qt5.so.1
dbroot=$work/rpm-test
db(){
 [ -d "$dbroot" ] && [ ! -L "$dbroot" ] && [ "$dbroot" = "$work/rpm-test" ] ||exit 32
 [ "$(findmnt -rn -o FSTYPE --target "$dbroot")" = tmpfs ] ||exit 33
 case "$1" in -qa|-V) ;;-e|-i) set -- "$@" --noscripts --notriggers;;*)exit 34;;esac
 "$bb" timeout -k 1 18 taskset -c 0 nice -n 19 rpm --root "$dbroot" --dbpath /var/lib/rpm "$@"
}
inventory(){
 "$bb" timeout -k 1 18 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' > stock-unsorted
 sort stock-unsorted > "$1"
 [ "$(wc -l < "$1")" = 795 ] ||exit 35
}
unpack(){
 [ "$PWD" = "$work" ] && [ ! -e "$private" ] && [ ! -L "$private" ] ||exit 36
 if rpm -q "$pkg" >/dev/null;then exit 37;fi
 [ "$(df -Pk /run|awk 'END{print $4}')" -gt 750000 ]
 [ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2300000 ]
 file=$work/gallery.rpm
 echo 'PKG_PIN  gallery.rpm' |sha256sum -c -
 rpm -K --nosignature "$file"
 [ "$(rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}' "$file")" = "$pkg-1.0.12-1.aarch64|HEADER_PIN" ]
 [ "$(rpm -qpl "$file"|wc -l)" -eq 4 ]
 if rpm -qpl "$file"|grep -vE '^/usr/(lib64/marble-gallery|share/licenses/adaptation-marble-gallery-preview)(/|$)';then exit 39;fi
 if rpm -qp --provides "$file"|grep -v "^$pkg";then exit 40;fi
 [ -z "$(rpm -qp --scripts "$file")" ] && [ -z "$(rpm -qp --triggers "$file")" ] ||exit 41
 [ ! -e "$dbroot" ]
 mkdir -p "$dbroot/var/lib/rpm"
 inventory initial
 "$bb" timeout -k 1 20 taskset -c 0 nice -n 19 rpmdb --exportdb > "$work/headers"
 "$bb" timeout -k 1 20 taskset -c 0 nice -n 19 rpmdb --root "$dbroot" --dbpath /var/lib/rpm --importdb < "$work/headers"
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' | sort > copied
 cmp initial copied
 db -i --test "$file"
 db -i "$file"
 db -V --noscripts "$pkg"
 [ ! -e "$private" ] && [ ! -L "$private" ]
 [ -f "$dbroot$private/$lib" ] && [ ! -L "$dbroot$private/$lib" ]
 echo "LIB_PIN  $dbroot$private/$lib" |sha256sum -c -
 echo "staged=$pkg-1.0.12-1.aarch64|headers_before=$(wc -l < initial)|files=4|production=unchanged"
}
undo(){
 db -e --test "$pkg"
 db -e "$pkg"
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > restored
 cmp initial restored
 inventory final
 cmp initial final
 [ ! -e "$dbroot$private" ] && [ ! -e "$dbroot/usr/share/licenses/$pkg" ] && [ ! -e "$private" ]
 echo "removed=$pkg|headers_after=$(wc -l < final)|production=unchanged"
}
