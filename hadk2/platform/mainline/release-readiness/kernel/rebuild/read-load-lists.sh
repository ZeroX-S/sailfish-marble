#!/bin/sh
# Only package-provided module lists and hashes. No runtime client data.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for root in /usr/share/marble-* /usr/libexec/marble-*;do
 [ -d "$root" ] || continue
 find "$root" -type f \( -name '*.sha256' -o -name SHA256SUMS -o -name '*.load' -o -name '*.list' -o -name '*.manifest' \) |while read -r f;do
  if grep -Eq '([.]ko(\.(zst|gz|xz))?$|^[a-fA-F0-9]{64}$|/sys/module/.*/notes/)' "$f";then
   printf "list=%s|owner=" "$f"; rpm -qf --qf '%{NAME}' "$f" || :;echo
   grep -E '([.]ko(\.(zst|gz|xz))?$|^[a-fA-F0-9]{64}$|/sys/module/.*/notes/)' "$f"|head -191
  fi
 done
done
