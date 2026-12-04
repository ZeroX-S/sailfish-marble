#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
repo_dir=$(cd -- "$script_dir/.." && pwd -P)
backup_gz=$repo_dir/work/backups/cust/cust-preimage.raw.gz
backup_sha=$repo_dir/work/backups/cust/cust-preimage.sha256
[[ $# -eq 0 || ( $# -eq 1 && $1 == --help ) ]] || { echo "Usage: ${0##*/}" >&2; exit 2; }
if [[ $# -eq 1 ]]; then echo "Usage: ${0##*/}"; exit 0; fi
[[ -f $backup_gz && -f $backup_sha ]] || { echo 'Missing full cust preimage backup' >&2; exit 1; }
gzip -t -- "$backup_gz" || { echo 'Compressed cust preimage is corrupt' >&2; exit 1; }
expected=$(awk 'NR==1 {print $1}' "$backup_sha")
[[ $expected =~ ^[[:xdigit:]]{64}$ ]] || { echo 'Invalid preimage SHA-256 file' >&2; exit 1; }
actual=$(gzip -dc -- "$backup_gz" | shasum -a 256 | awk '{print $1}')
bytes=$(gzip -dc -- "$backup_gz" | wc -c | tr -d ' ')
[[ $actual == "$expected" && $bytes == 2147483648 ]] || { echo 'Preimage digest or exact size verification failed' >&2; exit 1; }

quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }
gate=$(cat <<'REMOTE'
set -eu
fail() { echo "cust safety gate: $*" >&2; exit 1; }
set --
for f in /sys/class/block/*/uevent; do
 [ -r "$f" ] || continue
 if grep -qx 'PARTNAME=cust' "$f"; then set -- "$@" "$f"; fi
done
[ "$#" -eq 1 ] || fail "expected exactly one PARTNAME=cust (found $#)"
u=$1; dev=${u%/uevent}; dev=${dev##*/}
[ "$(cat "/sys/class/block/$dev/size")" = 4194304 ] || fail 'cust is not exactly 4194304 sectors'
[ -d "/sys/class/block/$dev/holders" ] || fail 'holders directory missing'
set -- "/sys/class/block/$dev/holders/"*
[ ! -e "$1" ] || fail 'cust has active holders'
mm=$(cat "/sys/class/block/$dev/dev")
while read -r source mountpoint rest; do
 if [ "${source#/dev/}" != "$source" ]; then
  n=${source##*/}
  if [ -r "/sys/class/block/$n/dev" ] && [ "$(cat "/sys/class/block/$n/dev")" = "$mm" ]; then fail "cust is mounted at $mountpoint"; fi
 fi
done < /proc/mounts
printf '/dev/%s\n' "$dev"
REMOTE
)
cust_dev=$("$script_dir/marble-ssh" "sh -c $(quote "$gate")") || { echo 'cust identity gate failed' >&2; exit 1; }
[[ $cust_dev == /dev/* && $cust_dev != *$'\n'* ]] || { echo 'Invalid device returned by identity gate' >&2; exit 1; }

restore=$(cat <<'REMOTE'
set -eu
dev=$1 expected=$2
fail() { echo "cust restore: $*" >&2; exit 1; }
tmp=$(mktemp /tmp/cust-preimage.XXXXXX.gz)
trap 'rm -f "$tmp"' EXIT
cat > "$tmp"
gzip -t "$tmp" || fail 'compressed input is corrupt'
actual=$(gzip -dc "$tmp" | sha256sum | awk '{print $1}')
[ "$actual" = "$expected" ] || fail 'received preimage digest mismatch'
bytes=$(gzip -dc "$tmp" | wc -c | tr -d ' ')
[ "$bytes" = 2147483648 ] || fail 'preimage size mismatch'
gzip -dc "$tmp" | dd of="$dev" bs=4M
sync
readback=$(dd if="$dev" bs=4M 2>/dev/null | sha256sum | awk '{print $1}')
[ "$readback" = "$expected" ] || fail "full-partition SHA-256 mismatch (got $readback)"
printf 'CUST_RESTORE_OK device=%s bytes=%s sha256=%s\n' "$dev" "$bytes" "$readback"
REMOTE
)
# Re-run the gate at the remote write boundary as well, so a changed target stops the restore.
"$script_dir/marble-ssh" "sh -c $(quote "$restore") marble-restore $(quote "$cust_dev") $(quote "$expected")" < "$backup_gz"
printf '\nSUCCESS: original cust preimage restored and full-partition hash verified.\n'
