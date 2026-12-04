#!/usr/bin/env bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--skip-backup] [LOCAL_EXT4_IMAGE]\n' "${0##*/}"
    printf 'Default image: lima marble-hadk:/var/lib/marble-hadk/marble-proper-v1/rootfs-cust-v1.ext4\n'
}
die() { printf '%s: %s\n' "${0##*/}" "$*" >&2; exit 1; }

skip_backup=0
image_arg=
while (($#)); do
    case $1 in
        --skip-backup) skip_backup=1 ;;
        --help) usage; exit 0 ;;
        -*) usage >&2; exit 2 ;;
        *) [[ -z $image_arg ]] || { usage >&2; exit 2; }; image_arg=$1 ;;
    esac
    shift
done

script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
repo_dir=$(cd -- "$script_dir/.." && pwd -P)
backup_dir=$repo_dir/work/backups/cust
backup_gz=$backup_dir/cust-preimage.raw.gz
backup_sha=$backup_dir/cust-preimage.sha256
expected_bytes=2147483648

# Identity is rechecked before every operation that touches the partition.
remote_gate=$(cat <<'REMOTE'
set -eu
fail() { echo "cust safety gate: $*" >&2; exit 1; }
set --
for f in /sys/class/block/*/uevent; do
    [ -r "$f" ] || continue
    if /bin/busybox grep -qx 'PARTNAME=cust' "$f"; then set -- "$@" "$f"; fi
done
[ "$#" -eq 1 ] || fail "expected exactly one PARTNAME=cust (found $#)"
uevent=$1
dev=${uevent%/uevent}; dev=${dev##*/}
[ -r "/sys/class/block/$dev/size" ] || fail "missing sysfs size for $dev"
sectors=$(cat "/sys/class/block/$dev/size")
[ "$sectors" = 4194304 ] || fail "cust size is $sectors sectors, expected 4194304"
bytes=$((sectors * 512))
[ "$bytes" -eq 2147483648 ] || fail "cust byte size mismatch"
[ -d "/sys/class/block/$dev/holders" ] || fail "missing holders directory"
set -- "/sys/class/block/$dev/holders/"*
[ ! -e "$1" ] || fail "cust has active holders"
# Compare mounted block device major:minor, not merely a textual alias.
mm=$(cat "/sys/class/block/$dev/dev") || fail "cannot read device number"
while read -r source mountpoint rest; do
    if [ "${source#/dev/}" != "$source" ]; then
        name=${source##*/}
        if [ -r "/sys/class/block/$name/dev" ] && [ "$(cat "/sys/class/block/$name/dev")" = "$mm" ]; then
            fail "cust is mounted at $mountpoint"
        fi
    fi
done < /proc/mounts
printf '/dev/%s\n' "$dev"
REMOTE
)
quote() { local s=${1//\'/\'\\\'\'}; printf "'%s'" "$s"; }
remote_gate_cmd="sh -c $(quote "$remote_gate")"
cust_dev=$("$script_dir/marble-ssh" "$remote_gate_cmd") || die 'cust identity gate failed'
[[ $cust_dev == /dev/* && $cust_dev != *$'\n'* ]] || die 'invalid device returned by identity gate'

mkdir -p -- "$backup_dir"
if ((skip_backup)); then
    [[ -f $backup_gz && -f $backup_sha ]] || die '--skip-backup requires both existing backup files'
    (gzip -t -- "$backup_gz") || die 'existing compressed preimage is corrupt'
    actual=$(gzip -dc -- "$backup_gz" | shasum -a 256 | awk '{print $1}') || die 'cannot verify existing preimage'
    expected=$(awk 'NR==1 {print $1}' "$backup_sha")
    [[ $expected =~ ^[[:xdigit:]]{64}$ && $actual == "$expected" ]] || die 'existing preimage SHA-256 does not verify'
    size=$(gzip -dc -- "$backup_gz" | wc -c | tr -d ' ')
    [[ $size == "$expected_bytes" ]] || die "existing preimage is $size bytes, expected $expected_bytes"
else
    tmp_gz=$(mktemp "$backup_dir/.cust-preimage.raw.gz.XXXXXX")
    tmp_sha=$(mktemp "$backup_dir/.cust-preimage.sha256.XXXXXX")
    trap 'rm -f -- "${tmp_gz:-}" "${tmp_sha:-}" "${image_tmp:-}"' EXIT
    # Hash the uncompressed stream while retaining the compressed byte-exact image.
    set +e
    "$script_dir/marble-ssh" "/bin/busybox dd if=$(quote "$cust_dev") bs=4M 2>/dev/null" \
        | tee >(shasum -a 256 | awk '{print $1}' > "$tmp_sha") \
        | gzip -c > "$tmp_gz"
    statuses=(${PIPESTATUS[@]})
    set -e
    [[ ${statuses[0]} -eq 0 && ${statuses[1]} -eq 0 && ${statuses[2]} -eq 0 ]] || die 'preimage backup stream failed'
    actual_size=$(gzip -dc -- "$tmp_gz" | wc -c | tr -d ' ')
    [[ $actual_size == "$expected_bytes" ]] || die "backup is $actual_size bytes, expected $expected_bytes"
    [[ $(wc -l < "$tmp_sha" | tr -d ' ') == 1 ]] || die 'failed to record preimage digest'
    mv -f -- "$tmp_gz" "$backup_gz"; tmp_gz=
    mv -f -- "$tmp_sha" "$backup_sha"; tmp_sha=
fi

# Resolve source in Lima by default; local image path is an explicit alternative.
if [[ -n $image_arg ]]; then
    [[ -f $image_arg && ! -L $image_arg ]] || die "image must be a regular non-symlink file: $image_arg"
    image_size=$(wc -c < "$image_arg" | tr -d ' ')
    image_sha=$(shasum -a 256 "$image_arg" | awk '{print $1}')
    image_stream=(cat -- "$image_arg")
else
    command -v limactl >/dev/null 2>&1 || die 'limactl is required for the default Lima image source'
    vm_path=/var/lib/marble-hadk/marble-proper-v1/rootfs-cust-v1.ext4
    image_size=$(limactl shell marble-hadk -- sh -lc "wc -c < '$vm_path'" | tr -d ' ')
    image_sha=$(limactl shell marble-hadk -- sha256sum "$vm_path" | awk '{print $1}')
    image_stream=(limactl shell marble-hadk -- cat "$vm_path")
fi
[[ $image_size =~ ^[0-9]+$ && $image_size -gt 0 && $image_size -le $expected_bytes ]] || die "invalid image size: $image_size (must be 1..$expected_bytes)"
[[ $image_sha =~ ^[[:xdigit:]]{64}$ ]] || die 'could not obtain valid source SHA-256'
printf 'Verified source image: %s bytes, SHA-256 %s\n' "$image_size" "$image_sha"

# Check the target once more immediately before starting the destructive stream.
cust_dev=$("$script_dir/marble-ssh" "$remote_gate_cmd") || die 'cust identity gate failed before flash'
flash_remote=$(cat <<'REMOTE'
set -eu
dev=$1 bytes=$2 digest=$3
bb() { if [ -x /bin/busybox ]; then /bin/busybox "$@"; else "$@"; fi; }
fail() { echo "cust flash: $*" >&2; exit 1; }
bb mkdir -p /tmp
tmp=$(bb mktemp /tmp/cust-image.XXXXXX)
trap 'bb rm -f "$tmp" "$tmp.gz"' EXIT
bb cat > "$tmp.gz"
bb gzip -t "$tmp.gz" || fail "compressed image stream is corrupt"
actual=$(bb gzip -dc "$tmp.gz" | bb wc -c | bb tr -d ' ')
[ "$actual" = "$bytes" ] || fail "decompressed image is $actual bytes, expected $bytes"
actual_sha=$(bb gzip -dc "$tmp.gz" | bb sha256sum | bb awk '{print $1}')
[ "$actual_sha" = "$digest" ] || fail "transit image digest mismatch"
bb gzip -dc "$tmp.gz" | bb dd of="$dev" bs=4M
bb sync
# Full raw partition readback hash, including untouched trailing bytes.
readback=$(bb dd if="$dev" bs=4M 2>/dev/null | bb sha256sum | bb awk '{print $1}')
# The image is allowed to be shorter than cust: compare written prefix first.
prefix=$(bb head -c "$bytes" "$dev" | bb sha256sum | bb awk '{print $1}')
[ "$prefix" = "$digest" ] || fail "readback prefix SHA-256 mismatch (got $prefix)"
printf 'CUST_FLASH_OK device=%s image_bytes=%s image_sha256=%s partition_sha256=%s\n' "$dev" "$bytes" "$digest" "$readback"
REMOTE
)
printf '%s\n' 'Flashing only the identity-checked cust partition; do not disconnect power or USB.'
"${image_stream[@]}" | gzip -c | "$script_dir/marble-ssh" \
    "sh -c $(quote "$flash_remote") marble-flash $(quote "$cust_dev") $(quote "$image_size") $(quote "$image_sha")"
printf '\nSUCCESS: cust image verified. Next: reboot and use fastboot boot boot-cust-v1.img.\n'
