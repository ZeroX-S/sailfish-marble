#!/bin/bash
# Run on ARM64 Linux or any host with gpg. No keyserver or persistent import.
set -euo pipefail
umask 077
export LC_ALL=C
key=BE6885DC16FA9420BA2DA558CB2904D42F7DA79C
sha=13b38d7c85e4e2e6a8c636253d21406dda81e4457d24f79f59d4ee2c2eb71120
grep -Fxq "key_sha256=$sha" device.log
echo "$sha  known.asc"|sha256sum --strict -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
g=(gpg --batch --no-options --homedir "$tmp" --no-auto-key-retrieve --no-auto-check-trustdb --no-autostart)
"${g[@]}" --import known.asc >/dev/null 2>"$tmp/import"
fingerprints(){
 "${g[@]}" --with-colons --show-keys "$1" |awk -F: '$1=="pub"{primary=1} $1=="fpr" && primary {print $10; primary=0}'
}
[ "$(fingerprints known.asc)" = "$key" ]
echo "trusted_primary=$key"
repos=(jolla adaptation)
if [ "${1:-}" = all ];then repos+=(apps hotfixes);fi
for r in "${repos[@]}";do
 [ "$(fingerprints "$r.key")" = "$key" ]
 verify(){
   "${g[@]}" --status-fd 1 --verify "$1" "$2" >"$tmp/status" 2>"$tmp/diagnostics" || return 1
   grep -E "^\\[GNUPG:\\] VALIDSIG $key [^ ]+ [0-9]+ .* 1 8 00 $key$" "$tmp/status" || return 1
   [ "$(grep -Fc '[GNUPG:] VALIDSIG ' "$tmp/status")" = 1 ] ||return 1
   ! grep -Eq '(EXPKEYSIG|EXPSIG|BADSIG|ERRSIG|REVKEYSIG|NO_PUBKEY)' "$tmp/status"
 }
 echo "checking=$r"
 "${g[@]}" --status-fd 1 --verify "$r.asc" "$r.xml" > "$tmp/test" 2>"$tmp/test-err" || { cat "$tmp/test" "$tmp/test-err";exit 2; }
 cat "$tmp/test"
 verify "$r.asc" "$r.xml" >/dev/null || exit 3
 sha256sum "$r.xml" "$r.asc"
 cp "$r.xml" "$tmp/changed"
 printf '\n' >>"$tmp/changed"
 if verify "$r.asc" "$tmp/changed";then exit 4;fi
 grep -Fq BADSIG "$tmp/status"
 echo "altered_index=rejected|repo=$r"
done
if verify adaptation.asc jolla.xml;then exit 5;fi
grep -Fq BADSIG "$tmp/status"
echo "signatures=verified|pinned_phone_key=1|repos=${#repos[@]}|rejected=$(( ${#repos[@]}+1 ))|new_keys=0"
