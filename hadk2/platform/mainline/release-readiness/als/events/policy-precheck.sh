# Exercise the exact %pre body in a separate private tree, using the
# candidate's board files and the still-required distribution files.
policy_precheck(){
 checkroot="$w/precheck"
 [ ! -e "$checkroot" ]
 mkdir -m 700 "$checkroot"
 [ "$(findmnt -nro FSTYPE --target "$checkroot")" = tmpfs ]
 for part in /usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/libsensorfw-qt5.so.0 /usr/lib64/libsensordatatypes-qt5.so.1 /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so /usr/lib64/mce/modules/filter-brightness-als.so /usr/lib/systemd/system/mce.service;do
   [ ! -e "$root$part" ] && [ ! -L "$root$part" ] ||exit 61
   mkdir -p "$checkroot$(dirname "$part")"
   cp -L "$part" "$checkroot$part"
 done
 for part in /usr/libexec/marble-official/mce/mce /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf /etc/mce/92-marble-dt2w-scale.ini;do
   [ -f "$root$part" ] && [ ! -L "$root$part" ] ||exit 62
   mkdir -p "$checkroot$(dirname "$part")"
   cp "$root$part" "$checkroot$part"
 done
 mkdir "$checkroot/bin"
 cp "$bb" "$checkroot/bin/busybox"
 ln -s busybox "$checkroot/bin/sha256sum"
 ln -s busybox "$checkroot/bin/sh"
 rpm -qp --qf '%{PREIN}' board/adaptation-marble-sensorfw-als-0.15.3-3.hadk2.6.aarch64.rpm > "$checkroot/pre"
 (
  cd "$checkroot"
  sha256sum -c - <<'PROOF'
ad1a99c217e35fb138174934adadf46a27ae643167c71ba40b729eda97f339c1  pre
a7e1beb47cd4a6775204ef710b8241d7793d91f38c0f96656c04b2f3df4e9d26  bin/busybox
PROOF
 )
 [ ! -e "$checkroot/dev" ] && [ ! -e "$checkroot/run" ] && [ ! -e "$checkroot/sys" ] ||exit 63
 PATH=/bin:/usr/sbin:/usr/bin:/sbin chroot "$checkroot" /bin/sh /pre > "$w/pre-results" 2>&1 || { cat "$w/pre-results"; exit 64; }
 [ "$(grep -c ': OK$' "$w/pre-results")" = 9 ] || { cat "$w/pre-results"; exit 65; }
 [ "$(stat -c %u:%g:%a "$root/usr/libexec/marble-als/mce")" = 0:0:755 ]
 [ "$(stat -c %u:%g:%a "$root/usr/lib/systemd/system/mce.service.d/99-marble-light.conf")" = 0:0:644 ]
 grep -Fx 'ExecStart=/usr/libexec/marble-als/mce --systemd' "$root/usr/lib/systemd/system/mce.service.d/99-marble-light.conf"
 echo "script_body=pre|root=$(basename "$root")|board=3|distribution=6|transaction_scripts=off"
 rm -rf -- "$checkroot"
}
