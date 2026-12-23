#!/bin/sh
set -eu
umask 077

stage=/run/marble-halium-vibrator
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
case "$(cat /marble-net/mainline-identity)" in
    '7b02612010000053 physical marble'|'7b02612010000054 physical marble') ;;
    *) exit 1 ;;
esac
[ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint / | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'
findmnt -nr -o FSTYPE --target "$stage" | grep -Fxq tmpfs
cd "$stage"
cp -R /usr/share/marble-halium/vibrator/. ./
sha256sum -c SHA256SUMS >/dev/null
boot=$(cat /proc/sys/kernel/random/boot_id)
exec /bin/sh ./phone-vibrator-probe.sh "$boot" --serve
