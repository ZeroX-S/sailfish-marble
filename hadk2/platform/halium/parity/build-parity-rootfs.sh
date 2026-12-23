#!/bin/bash
# Build a dedicated, RAM-only copy of the 5.3.0.26 Halium candidate.
set -euo pipefail

if [[ $# != 7 || $(uname -s) != Linux || $(uname -m) != aarch64 || $(id -u) != 0 ]]; then
    echo "usage (root on ARM64 Linux): $0 BASE_ROOT USERLAND_DIR V9_INPUT_DIR SOFTDEP_SOURCE GSI_IMG VENDOR_IMG NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi

base=$(realpath -e -- "$1")
userland=$(realpath -e -- "$2")
inputs=$(realpath -e -- "$3")
softdep=$(realpath -e -- "$4")
gsi=$(realpath -e -- "$5")
vendor=$(realpath -e -- "$6")
output=$(realpath -m -- "$7")
source_dir=$(cd -- "$(dirname -- "$0")" && pwd)
qemu_dir=$(dirname -- "$source_dir")/qemu
parent=$(dirname -- "$output")
[[ "$base" != / && "$output" != "$base" && "$output" != "$base/"* ]]
[[ -d "$parent" && ! -e "$output" && ! -L "$output" ]]
grep -Fxq 'ID=sailfishos' "$base/etc/sailfish-release"
grep -Fxq 'VERSION_ID=5.3.0.26' "$base/etc/sailfish-release"

gsi_sha=5cb1ab226b99229d2022dbe7ed8523db14228ddabf15790db7a64d9ceafc322c
vendor_sha=93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59
printf '%s  %s\n%s  %s\n' "$gsi_sha" "$gsi" "$vendor_sha" "$vendor" | sha256sum --strict -c -
(cd "$userland/rpms" && sha256sum --strict -c "$userland/SHA256SUMS.userland-rpms")
(cd "$inputs" && sha256sum --strict -c v9-assets.sha256)
tar -tzf "$inputs/v9-assets.tar.gz" |
    awk '
        $0 != "lib/" && $0 !~ /^lib\/(firmware|modules)\// { invalid = 1 }
        /(^|\/)\.\.($|\/)/ { invalid = 1 }
        END { exit invalid }
    '

staging=$(mktemp -d -- "$parent/.marble-parity.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
root=$staging/root
rpmdir=/var/tmp/marble-parity-rpms
mkdir -- "$root"
cp -ax -- "$base/." "$root/"
mkdir -- "$root$rpmdir"

inventory()
{
    chroot "$root" /usr/bin/rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n' |
        LC_ALL=C sort
}
inventory > "$staging/baseline-installed.tsv"
[ "$(wc -l < "$staging/baseline-installed.tsv")" = 476 ]
chroot "$root" /usr/bin/rpm -q droid-config-halium-marble-0.1-5.noarch

packages=()
while read -r digest filename; do
    [[ "$digest" =~ ^[a-f0-9]{64}$ && "$filename" == "${filename##*/}" && "$filename" == *.rpm ]]
    install -m 0644 -- "$userland/rpms/$filename" "$root$rpmdir/$filename"
    packages+=("$rpmdir/$filename")
done < "$userland/SHA256SUMS.userland-rpms"
[ "${#packages[@]}" = 244 ]

while read -r digest path; do
    filename=${path##*/}
    printf '%s  %s\n' "$digest" "$inputs/tools/$filename" | sha256sum --strict -c -
    case "$filename" in
        kmod-libs-*)
            chroot "$root" /usr/bin/rpm -q "${filename%.rpm}"
            ;;
        alsa-utils-*.aarch64.rpm|kmod-[0-9]*.aarch64.rpm|strace-*.aarch64.rpm)
            install -m 0644 -- "$inputs/tools/$filename" "$root$rpmdir/$filename"
            packages+=("$rpmdir/$filename")
            ;;
        *) echo "Unexpected diagnostic package: $filename" >&2; exit 1 ;;
    esac
done < "$inputs/tools/inputs.tsv"
[ "${#packages[@]}" = 247 ]

cp "$staging/baseline-installed.tsv" "$staging/expected-installed.tsv"
queries=()
for path in "${packages[@]}"; do
    queries+=("$root$path")
done
rpm -qp --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n' "${queries[@]}" >> "$staging/expected-installed.tsv"
LC_ALL=C sort -o "$staging/expected-installed.tsv" "$staging/expected-installed.tsv"
SYSTEMD_OFFLINE=1 chroot "$root" /usr/bin/rpm -ivh --test "${packages[@]}" 2>&1 | tee "$staging/install-test.log"
SYSTEMD_OFFLINE=1 chroot "$root" /usr/bin/rpm -ivh "${packages[@]}" 2>&1 | tee "$staging/install.log"
inventory > "$staging/installed.tsv"
cmp "$staging/expected-installed.tsv" "$staging/installed.tsv"
rm -r -- "$root$rpmdir"

[[ -d "$root/lib" && ! -L "$root/lib" ]]
tar --no-same-owner --no-overwrite-dir -xzf "$inputs/v9-assets.tar.gz" -C "$root"
install -d -m 0755 "$root/etc/modprobe.d"
awk '$1 == "softdep" { print }' "$softdep" > "$root/etc/modprobe.d/90-marble-softdeps.conf"
[ "$(wc -l < "$root/etc/modprobe.d/90-marble-softdeps.conf")" = 7 ]
install -D -m 0755 "$source_dir/probe-runtime.sh" "$root/usr/libexec/marble-parity-probe"

for directory in dev etc/marble-halium proc run sys var/lib/lxc/android; do
    mkdir -p "$root/$directory"
done
images=$root/var/lib/lxc/android
ln -- "$gsi" "$images/android-rootfs.img"
ln -- "$vendor" "$images/vendor.img"
printf '%s  android-rootfs.img\n%s  vendor.img\n' "$gsi_sha" "$vendor_sha" > "$root/etc/marble-halium/images.sha256"

install -m 0755 "$qemu_dir/systemd-init.sh" "$root/marble-halium-qemu-init"
install -m 0755 "$qemu_dir/systemd-witness.sh" "$root/marble-halium-qemu-witness"
printf '%s\n' 5.3.0.26 > "$root/marble-halium-qemu-release"
cat > "$root/usr/lib/systemd/system/marble-halium-qemu.target" <<'UNIT'
[Unit]
Description=Marble Halium QEMU systemd test
DefaultDependencies=no
Wants=marble-halium-qemu-witness.service
UNIT
cat > "$root/usr/lib/systemd/system/marble-halium-qemu-witness.service" <<'UNIT'
[Unit]
Description=Validate Sailfish PID1, Halium Android property and shutdown
DefaultDependencies=no
Wants=droid-hal-init.service
After=droid-hal-init.service

[Service]
Type=oneshot
ExecStart=/marble-halium-qemu-witness
StandardOutput=tty
StandardError=tty
TTYPath=/dev/console
TimeoutStartSec=60
UNIT

(cd "$root" && find . -print0 | LC_ALL=C sort -z | cpio --null --quiet -o --format=newc) |
    gzip -1 > "$staging/rootfs.cpio.gz"
rm -- "$images/android-rootfs.img" "$images/vendor.img"
(cd "$staging" && sha256sum rootfs.cpio.gz installed.tsv > SHA256SUMS)
mv -T -- "$staging" "$output"
trap - EXIT
cat "$output/SHA256SUMS"
printf 'marble_halium_parity_root=ready|release=5.3.0.26|packages=723|scope=ram-only\n'
