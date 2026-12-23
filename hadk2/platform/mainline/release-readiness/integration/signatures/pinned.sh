#!/bin/sh
# Only the identity of the already-installed release public key. Never import.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
key=gpg-pubkey-2f7da79c-5f7b0fd1
rpm -q --qf 'public_key_header=%{SHA1HEADER}\n' "$key"
printf 'key_sha256='
rpm -q --qf '%{DESCRIPTION}\n' "$key"|sha256sum |cut -c1-64
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
