#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum
rpm -qa --qf '%{NAME}\n'|sort -u|wc -l
echo "files_with_hard_pins="
for dir in /usr/libexec/marble-official /usr/libexec/marble-halium* /usr/share/marble-halium /etc/systemd/system /usr/lib/systemd/system /opt/marble;do
 [ -d "$dir" ] ||continue
 find "$dir" -type f -size -250k \( -name '*.conf' -o -name '*.service' -o -name '*.sh' -o -name 'start*' -o -name '*.sha256' -o -name 'SHA256SUMS' -o -name 'assert*' -o -name 'run-*' \) -exec grep -lE 'libhybris-platformcommon|58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb|libhybris-0.0.5.58|1.14.1.bso' {} + |head -21
done
rpm -q --whatrequires libhybris|head -15
p=/usr/lib64/libhybris-platformcommon.so.1.0.0
ldd -r "$p" 2>&1|grep -E 'not found|undefined symbol|libgralloc' |head -12
ls -l /usr/lib64/libhybris-platformcommon* /usr/lib64/libgralloc*
sha256sum /etc/ld.so.cache
echo "lock=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_tklock_mode)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
