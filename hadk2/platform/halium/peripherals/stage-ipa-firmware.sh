#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

image=$(realpath "${1:?offline modem-slot FAT image required}")
manifest=$(realpath "${2:?v9 ipa-firmware.sha256 required}")
output=$(cd -- "$(dirname -- "${3:?new output directory required}")" && pwd -P)/$(basename -- "$3")
[[ -f $image && ! -e $output && ! -L $output ]]

printf '%s  %s\n' 136d96e71f51011c54c6c18c907d498df944c1456660ae99925b9965b043c32f "$manifest" |
    sha256sum -c -
work=$(mktemp -d "${output%/*}/.ipa-v9.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/image" "$work/bundle/root/lib/firmware"

while read -r _ entry; do
    mcopy -i "$image" "::/$entry" "$work/$entry"
done < "$manifest"
(cd -- "$work" && sha256sum -c "$manifest")
for blob in "$work/image/"*; do
    install -m 0644 "$blob" "$work/bundle/root/lib/firmware/"
done
(
    cd -- "$work/bundle"
    tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 --numeric-owner -C root -czf overlay.tar.gz .
    sha256sum overlay.tar.gz > SHA256SUMS
    sha256sum "$image" > source-image.sha256
    sha256sum root/lib/firmware/* > firmware.sha256
)
[[ ! -e $output && ! -L $output ]]
mv -T -- "$work/bundle" "$output"
