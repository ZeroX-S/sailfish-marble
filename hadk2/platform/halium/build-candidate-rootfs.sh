#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

if [[ $# != 3 || $(uname -s) != Linux || $(uname -m) != aarch64 || $(id -u) != 0 ]]; then
    echo "usage (root on ARM64 Linux): $0 CLEAN_SAILFISH_5.3.0.22_ROOT LOCKED_RPM_DIRECTORY NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
base=$(realpath -e -- "$1")
rpm_dir=$(realpath -e -- "$2")
output=$(realpath -m -- "$3")
output_parent=$(dirname -- "$output")
[[ "$base" != / && "$output" != "$base" && "$output" != "$base/"* ]]
[[ -d "$output_parent" && ! -e "$output" && ! -L "$output" ]]
grep -qx 'ID=sailfishos' "$base/etc/sailfish-release"
grep -qx 'VERSION_ID=5.3.0.22' "$base/etc/sailfish-release"

staging=$(mktemp -d -- "$output_parent/.marble-halium.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
mkdir -p "$staging"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},rpms,root}

while read -r digest url; do
    [[ -n "$digest" && "$digest" != \#* ]] || continue
    file=${url##*/}
    install -m 0644 -- "$rpm_dir/$file" "$staging/rpms/$file"
    (cd "$staging/rpms" && printf '%s  %s\n' "$digest" "$file" | sha256sum -c -)
done < "$source_dir/runtime-rpms.lock"

spec="$source_dir/rpm/droid-config-halium-marble.spec"
package=$(rpmspec -q --srpm --qf '%{name}-%{version}' "$spec")
mkdir -p -- "$staging/$package"
cp -a -- "$source_dir/sparse" "$staging/$package/"
tar --exclude='._*' --exclude='.DS_Store' -C "$staging" -czf "$staging/rpmbuild/SOURCES/$package.tar.gz" "$package"
rm -rf -- "$staging/$package"
rpmbuild --define "_topdir $staging/rpmbuild" --target noarch -bb "$spec"
cp -- "$staging"/rpmbuild/RPMS/noarch/droid-config-halium-marble-*.rpm "$staging/rpms/"
rm -rf -- "$staging/rpmbuild"

root="$staging/root"
cp -ax -- "$base/." "$root/"
chroot "$root" /usr/bin/rpm -q rpm lipstick-jolla-home-qt5 systemd
if chroot "$root" /usr/bin/rpm -q droid-config-marble >/dev/null; then
    echo "The source root contains the existing direct-KMS device adaptation." >&2
    exit 1
fi

install -d -m 0755 "$root/var/tmp/marble-halium-rpms/empty-repos"
packages=()
for rpm in "$staging"/rpms/*.rpm; do
    file=${rpm##*/}
    install -m 0644 "$rpm" "$root/var/tmp/marble-halium-rpms/$file"
    packages+=("/var/tmp/marble-halium-rpms/$file")
done

# The local device package and some OBS RPMs are unsigned. Every upstream
# RPM passed the checked-in SHA-256 lock before it entered this transaction.
zypper=(/usr/bin/zypper --non-interactive --no-refresh --no-gpg-checks
    --reposd-dir /var/tmp/marble-halium-rpms/empty-repos
    install --no-recommends --allow-vendor-change --force-resolution)
chroot "$root" "${zypper[@]}" --dry-run "${packages[@]}" | tee "$staging/solver.log"
chroot "$root" "${zypper[@]}" "${packages[@]}" | tee "$staging/install.log"
rm -r -- "$root/var/tmp/marble-halium-rpms"

for rpm in "$staging"/rpms/*.rpm; do
    nevra=$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpm")
    chroot "$root" /usr/bin/rpm -q "$nevra"
done
chroot "$root" /usr/bin/rpm -q rpm lipstick-jolla-home-qt5 systemd
chroot "$root" /usr/bin/rpm -qf /usr/lib64/libEGL.so.1 /usr/lib64/libGLESv2.so.2
chroot "$root" /usr/bin/lxc-start --version
install -d -m 0755 "$root"/{android,etc/marble-halium}
for path in system vendor apex; do
    test "$(readlink "$root/$path")" = "/android/$path"
done
chroot "$root" /usr/bin/rpm -qa --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' |
    LC_ALL=C sort > "$staging/rpm-manifest.txt"
(cd "$staging/rpms" && sha256sum -- *.rpm) > "$staging/SHA256SUMS.rpms"
mv -T -- "$staging" "$output"
trap - EXIT
printf 'marble_halium_rootfs=ready|profile=api32|release=5.3.0.22|scope=rpm-and-lxc-userspace\n'
