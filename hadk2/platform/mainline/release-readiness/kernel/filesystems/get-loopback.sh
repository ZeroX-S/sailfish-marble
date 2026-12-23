#!/bin/bash
# Collect packages for a disconnected, transient ARM64 guest. No package install.
set -euo pipefail
export LC_ALL=C
[[ "$PWD" = /var/tmp/marble-kabi.*/fs-lab ]]
mkdir -p loopback/debs
cd loopback
pkgs=(samba samba-libs samba-common-bin samba-common libwbclient0 libldb2 libtalloc2 libtdb1 libtevent0t64 libavahi-client3 libavahi-common3 libcups2t64 nfs-ganesha nfs-ganesha-mem rpcbind libntirpc4.3t64 libnfsidmap1)
apt-get --print-uris download "${pkgs[@]}" > plan
[ "$(wc -l <plan)" = "${#pkgs[@]}" ]
cd debs
while read -r url file size sum;do
 [[ "$url" = "'http://ports.ubuntu.com/ubuntu-ports/pool/"* && "$file" =~ ^[A-Za-z0-9.+%_~-]+_(arm64|all).deb$ ]]
 url=${url//\'/};url=${url/http:/https:}
 printf '%s\n' "$file"
 [ -f "$file" ] || curl --retry 2 --fail --silent --show-error --location --max-time 60 "$url" -o "$file"
 echo "${sum#SHA512:}  $file"|sha512sum -c -
done < ../plan
sha256sum *.deb > ../deb-hashes
mkdir ../staging
for f in *.deb;do dpkg-deb -x "$f" ../staging;done
echo "collected=${#pkgs[@]}|installed=0"
