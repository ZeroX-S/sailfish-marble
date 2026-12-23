#!/bin/sh
# QEMU-only package identity check, with no service activation.
set -eu
[ "$(tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
grep -qw 'marble_offline=1' /proc/cmdline
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/snd ] ||exit 8
[ -d /marble-lab ]
[ "$(rpm -q adaptation-marble-dsme-temperature)" = adaptation-marble-dsme-temperature-0.1-1.hadk2.4.aarch64 ]
[ "$(rpm -q adaptation-marble-usb-modes)" = adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64 ]
rpm -V --noscripts adaptation-marble-dsme-temperature adaptation-marble-usb-modes
echo '711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f  /usr/lib64/dsme/marble-iphb.so
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b  /usr/libexec/marble-usb/usb_moded
43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c  /usr/sbin/usb_moded
ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac  /etc/dsme/modules.conf'|sha256sum -c -
[ "$(wc -l </etc/dsme/modules.conf)" = 22 ]
[ "$(grep -c '^marble-iphb.so$' /etc/dsme/modules.conf)" = 1 ]
if grep -q '^iphb.so$' /etc/dsme/modules.conf;then exit 10;fi
/usr/libexec/marble-usb/usb_moded -I >/run/candidate.xml
/usr/sbin/usb_moded -I > /run/stock.xml
cmp /run/candidate.xml /run/stock.xml
[ -s /run/candidate.xml ]
echo 'release_pair=verified|kernel=hadk2|dsme=1.hadk2.4|usb=mer71-1|activated=0'
