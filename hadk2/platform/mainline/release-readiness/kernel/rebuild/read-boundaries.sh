#!/bin/sh
# Read only static device service scripts, never target accounts or user files.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo release=$(uname -r)
tr '\0' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
for dir in /usr/libexec/marble-* /usr/share/marble-* /usr/lib/systemd/system /etc/systemd/system; do
 [ -d "$dir" ] || continue
 find "$dir" -xdev -type f -size -256k 2>/dev/null|while IFS= read -r f;do
  case "$f" in
   */system/*) case "$f" in *marble*|*halium*|*droid-hal*) ;; *) continue;;esac;;
   *.sh|*/load-*|*/prepare|*/prepare-*|*/start-*|*/run-*|*/modules.load|*/load|*/modules.list|*/modules*.sha256|*module*.sha256|*/SHA256SUMS|*/modules.conf|*/kernel.release) ;;
   *) continue;;
  esac
  if grep -IqE '7[.]2[.]8|/lib/modules/|overlay[.]ko|modprobe [^|]*overlay|(^|/)(nf_nat|nf_reject_ipv[46]|xt_nat|dummy)[.]ko' "$f"; then
    owner=$(rpm -qf --qf '%{NAME}' "$f" 2>/dev/null || :)
    case "$owner" in *' '*|'') owner=unowned;;esac
    awk -v f="$f" -v o="$owner" '
    /7[.]2[.]8|\/lib\/modules\/|overlay[.]ko|modprobe [^|]*overlay|(^|\/)(nf_nat|nf_reject_ipv[46]|xt_nat|dummy)[.]ko/ {
      reason="release-text"
      if($0~/uname.*-r|kernel.release/) reason="release-guard"
      if($0~/\/lib\/modules/) reason="module-path"
      if($0~/overlay[.]ko|modprobe [^|]*overlay/) reason="overlay"
      if($0~/marble-focus-overlay[.]ko/) reason="focus-module"
      print "rule|"f"|"FNR"|"o"|"reason
    }' "$f"
  fi
 done
done
for dir in /usr/libexec/marble-* /usr/share/marble-*;do
 [ -d "$dir" ] || continue
 find "$dir" -xdev -type f -name '*.ko'|while IFS= read -r f;do
  h=$(sha256sum "$f"|cut -d' ' -f1)
  printf 'payload|%s|%s\n' "$f" "$h"
 done
done
