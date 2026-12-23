#!/bin/bash
set -euo pipefail
source_dir=$(CDPATH="" cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$1"
cd "$1"
while read -r sum url;do
 [[ "$url" = https://repo.sailfishos.org/*/libhybris*.aarch64.rpm ]]
 name=${url##*/}
 if [ ! -s "$name" ];then
   stage=$(mktemp ".stock.XXXXXXXX")
   trap 'rm -f "$stage"' EXIT
   curl -fsSL --max-time 60 --retry 1 --connect-timeout 10 "$url" -o "$stage"
   printf '%s  %s\n' "$sum" "$stage" |shasum -a256 -c -
   mv "$stage" "$name"
   trap - EXIT
 fi
 printf '%s  %s\n' "$sum" "$name"|shasum -a256 -c -
done < "$source_dir/stock.lock"
