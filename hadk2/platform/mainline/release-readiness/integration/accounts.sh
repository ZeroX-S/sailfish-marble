#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for key in system radio nfc marble-wifi;do
 getent passwd "$key" |cut -d: -f1,3,4,6,7
 getent group "$key" |cut -d: -f1,3
done
rpm -q ssu-vendor-data-jolla
rpm -V --noscripts ssu-vendor-data-jolla || :
for p in /etc/pki/rpm-gpg/gpg-pubkey-*.asc;do sha256sum "$p";done
