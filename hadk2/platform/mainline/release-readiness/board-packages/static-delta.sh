#!/bin/sh
# Read the observed device-adaptation version for three package assets only.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for f in /etc/sysconfig/marble-dt2w /usr/share/marble-halium/vibrator/phone-vibrator-probe.sh /usr/share/marble-halium/physical-radio/SHA256SUMS;do
 [ ! -L "$f" ] && [ -f "$f" ] && [ "$(stat -c %u "$f")" = 0 ] && [ "$(stat -c %s "$f")" -lt 32000 ] ||exit 3
 case "$f" in
 */marble-dt2w) grep -Eq '^(enabled|disabled|1|0)$' "$f";;
 */phone-vibrator-probe.sh) head -1 "$f" |grep -q '^#!/bin/sh';;
 */SHA256SUMS) (cd /usr/share/marble-halium/physical-radio && /usr/libexec/marble-official/busybox sha256sum -s -c SHA256SUMS);;
 esac
 echo "file=$f|$(stat -c '%a' "$f")|$(sha256sum "$f"|cut -d' ' -f1)"
 /usr/libexec/marble-official/busybox base64 "$f"|tr -d '\n';echo
done
stat -c 'ofono_mode=%a|owner=%U|group=%G' /var/lib/ofono/provisioning
