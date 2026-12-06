#!/usr/bin/env bash
# Run from the checkout on the macOS host. Requires the running marble-hadk
# aarch64 Lima VM with the stock and sfos-5322 roots, passwordless sudo in the
# VM, and access to releases.jolla.com for the pinned SDK packages.
set -euo pipefail
umask 022
export LC_ALL=C TZ=UTC

name=libQt5Compositor.so.5.6.3
patch_name=wl-shm-premultiplied-alpha.patch
here=$(cd -- "$(dirname -- "$0")" && pwd)
base=/var/lib/marble-hadk

if [[ ${1:-} != --vm ]]; then
    vm=(limactl shell --workdir /tmp marble-hadk --)
    project=$(cd "$here/../../.." && pwd)
    out=$project/work/builds/qtwayland-shm-premul
    mkdir -p -- "$out"
    stage=$(mktemp -d "$out/.build.XXXXXX")
    trap 'rm -rf -- "$stage"' EXIT

    "${vm[@]}" sudo -n install -d -o "$("${vm[@]}" id -u)" -g "$("${vm[@]}" id -g)" \
        "$base/build-qtwayland-premul"
    job=$("${vm[@]}" mktemp -d "$base/build-qtwayland-premul/build.XXXXXX")
    printf 'Lima build directory: %s\n' "$job"
    COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -C "$here" -cf - build.sh "$patch_name" |
        "${vm[@]}" tar -xf - -C "$job"
    "${vm[@]}" bash "$job/build.sh" --vm
    "${vm[@]}" cat "$job/$name" > "$stage/$name"
    digest=$("${vm[@]}" sha256sum "$job/$name")
    local_digest=$(shasum -a 256 "$stage/$name")
    [[ ${digest%% *} == "${local_digest%% *}" ]]
    chmod 0755 "$stage/$name"
    mv -f -- "$stage/$name" "$out/$name"
    printf 'SHA-256 %s  %s\n' "${digest%% *}" "$out/$name"
    exit
fi

[[ $(uname -m) == aarch64 && $here == "$base/build-qtwayland-premul/"build.* ]]
cd "$here"
stock=$base/build-camera-viewfinder/root
source=$base/build-camera-viewfinder/way
tools_root=$base/sfos-5322/rootfs
sysroot=$here/sysroot
cache=$base/build-qtwayland-premul/rpms
release=https://releases.jolla.com/releases/5.3.0.22/jolla/aarch64/oss/aarch64
commit=5c44329857c899dae7deef87eb35c17cc2b73923
grep -Fxq VERSION_ID=5.3.0.22 "$stock/etc/sailfish-release"
test "$(git -C "$source" rev-parse HEAD)" = "$commit"
export SOURCE_DATE_EPOCH=$(git -C "$source" show -s --format=%ct "$commit")

# Copy the stock userspace and put a clean source snapshot at a fixed path
# inside the private chroot. Only this copy receives SDK files and the patch.
mkdir -p "$sysroot"/{build,dev,etc,tmp} "$cache"
sudo -n cp -a --reflink=auto -t "$sysroot" "$stock"/{bin,sbin,lib,lib64,usr}
git -C "$source" archive "$commit" | tar -xf - -C "$sysroot/build"
patch --batch --fuzz=0 -d "$sysroot/build" -p1 < "$patch_name"
touch "$sysroot/build/.git"  # Mirrors the QtWayland RPM %build section.
chmod 1777 "$sysroot/tmp"
sudo -n mknod -m 666 "$sysroot/dev/null" c 1 3
sudo -n mknod -m 666 "$sysroot/dev/urandom" c 1 9
printf '%s\n' /lib64 /usr/lib64 > "$sysroot/etc/ld.so.conf"

# syncqt.pl uses the Perl installation already present in the 5.3.0.22 SDK root.
sudo -n cp -a "$tools_root/usr/bin/perl" "$sysroot/usr/bin/"
sudo -n cp -a "$tools_root/usr/lib64/"libperl.so* "$tools_root/usr/lib64/perl5" "$sysroot/usr/lib64/"
sudo -n cp -a "$tools_root/usr/share/perl5" "$sysroot/usr/share/"

# Filenames and SHA-256 digests from the Sailfish 5.3.0.22 OSS RPM metadata.
# Extract into the private sysroot without running RPM installation scripts.
while read -r file checksum; do
    rpm=$cache/$file
    if [[ ! -f $rpm ]]; then
        download=$(mktemp "$cache/.download.XXXXXX")
        curl -fLsS --connect-timeout 15 --max-time 180 --retry 2 "$release/$file" -o "$download"
        printf '%s  %s\n' "$checksum" "$download" | sha256sum --check --status
        mv -f -- "$download" "$rpm"
    fi
    printf '%s  %s\n' "$checksum" "$rpm" | sha256sum --check --status
    rpm2cpio "$rpm" | (cd "$sysroot" && sudo -n cpio -idmu --quiet --no-absolute-filenames)
done <<'RPMS'
binutils-2.46+git1-1.10.16.jolla.aarch64.rpm fea60d83c761a8bbcd7f365c1ce487d65cfdb71a56011d7e0f1ba5cf4d518ab6
cpp-13.5.0+git1-1.10.2.jolla.aarch64.rpm 18fba30ede694e263ca4c8b5ee5b5a56d5636e64d8c5d8fdb8bfc660df94b466
gcc-13.5.0+git1-1.10.2.jolla.aarch64.rpm 0ad23765ba9bd2b0bd5ce226900438dce4935aa8f30eab409edfda99343aa392
gcc-c++-13.5.0+git1-1.10.2.jolla.aarch64.rpm 606a9fedcc207dd3c13b998601d5dc1c50fe6f2c34aef83ec8c01c16819919ed
fontconfig-devel-2.13.96+git3-1.5.7.jolla.aarch64.rpm 280dbfa8127e484fdc42ca4194aa95a474c163ad112890ac036ab4787c85638f
gmp-6.3.0-1.7.5.jolla.aarch64.rpm bcbac7af01258129643bbe2f1667a6d26bd85d27a55e84a3e649ad8e5ea476e9
libstdc++-devel-13.5.0+git1-1.10.2.jolla.aarch64.rpm 1d690a64e2d283dde7c295dc11e322dca9e88f31e9f9ef3b8cc03acc798a7c1c
make-4.4.1-1.6.4.jolla.aarch64.rpm 0ab596cbdcc424df2bac961dc244579ce43d6d8268a16b2953caad4103655531
mpc-1.3.1+git1-1.13.6.jolla.aarch64.rpm 6544e8b2bdf8f33f42457c6f3c4243eb6e00f5d0e94d89fc6148b536bb09c97f
mpfr-4.2.1-1.7.5.jolla.aarch64.rpm c6697d9763b465e0730b2b54de07db70f5adc025e55559137b46fc6005a991de
pkgconfig-0.29.2+git1-1.5.8.jolla.aarch64.rpm b0d0180c79fe5bfd6748c2b481b192884b94d625edfa2c9895bd27a7f8785f7b
qt5-qmake-5.6.3+git61-1.20.1.jolla.aarch64.rpm 2ddc392cf4108352c34f29558c2d30bff373b57cd8599fbeb54c4c4feb1c4395
qt5-tools-5.6.3+git61-1.20.1.jolla.aarch64.rpm c1cd334fe9a5b7489fb4355a67babad75f0b93d4d8b3059ed1cd473781985f37
qt5-qtcore-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm 69fd81dbea763baf72340e2bb08b9758204959a2e114cf59b780ec0345cafb6a
qt5-qtgui-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm 908eeab267a678ef729edd1badafe72a7d1ad6862a6dc9b46232fe36cdcba3b2
qt5-qtnetwork-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm c9dcc88c97c69a514066fbfad72086397cb46ac8224c150cc181b035d1668441
qt5-qtdbus-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm 83263370cf5aa9785781b979eb41b31ec11340078765d7ab3e50d1252bc4e7bd
qt5-qtplatformsupport-devel-5.6.3+git61-1.20.1.jolla.aarch64.rpm ac9962b15639b08beb8aff44339e13453a4b3e4050ea0f0edd484b7f686678ef
qt5-qtdeclarative-devel-5.6.3+git28-1.9.5.jolla.aarch64.rpm a0eed80b42843af6daaceb2a7f57022afe88493ac4a77ecf571256277331a7eb
qt5-qtdeclarative-qtquick-devel-5.6.3+git28-1.9.5.jolla.aarch64.rpm a752f070550d2cfc80fee9bbf22fd2d15b1a831bcabd0f9fec98bae3262970d9
libxkbcommon-devel-1.3.1+git1-1.6.9.jolla.aarch64.rpm 9468d0e58420f67395b4679f3b025fce6847333234b5ab77852aca61b2ad4b01
wayland-devel-1.26.0+git1-1.10.2.jolla.aarch64.rpm 964cc664eee005d8aed64bc92881f0bcdc25b30077564b91d30862a08a311a14
wayland-egl-devel-1.26.0+git1-1.10.2.jolla.aarch64.rpm 265fccb1ebbddf443525769708b2188b0099003f6d87555baffef8f7099b6c04
mesa-llvmpipe-libEGL-devel-25.1.9+git1-1.10.1.jolla.aarch64.rpm abd0628ed157dde09e5ae84b8ed402d53529971d5ce6a16d0505f19009640930
mesa-llvmpipe-libGLESv2-devel-25.1.9+git1-1.10.1.jolla.aarch64.rpm 1daf1f96b20f83b24c3fde486b746c0fe65b497c4351f24038bcd72a860ad68f
libffi-devel-3.4.6+git1-1.8.4.jolla.aarch64.rpm ab3024ab8eb61871412177085dc958804b047d53f9601da3d67fc93aa5b8ac07
RPMS

sudo -n chroot "$sysroot" /sbin/ldconfig
jobs=$(nproc)
if ! sudo -n chroot --userspec="$(id -u):$(id -g)" "$sysroot" /usr/bin/env -i \
    PATH=/usr/bin:/bin LC_ALL=C TZ=UTC HOME=/tmp SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
    QTDIR=/usr/share/qt5 QT_WAYLAND_GL_CONFIG=wayland_egl /bin/sh -ec '
        cd /build
        qmake=/usr/lib64/qt5/bin/qmake
        jobs=$1
        # The stock cross-linker uses as-needed. Apply it with native GCC too.
        set -- "CONFIG += wayland-compositor" "QMAKE_LFLAGS += -Wl,--as-needed"
        "$qmake" qtwayland.pro "$@"
        for feature in wayland wayland_cursor wayland_scanner wayland_egl xkbcommon; do
            grep -Eq "(^|[[:space:]])config_$feature([[:space:]]|$)" .qmake.cache
        done
        cd src
        "$qmake" src.pro "$@"
        make -j "$jobs" sub-compositor
    ' sh "$jobs" > build.log 2>&1; then
    tail -80 build.log >&2
    exit 1
fi

library=$sysroot/build/lib/$name
for symbol in _ZNK17QWaylandBufferRef5imageEv _ZN9QtWayland13SurfaceBuffer5imageEv; do
    objdump -d --disassemble="$symbol" "$library"
done > shm-image.asm
grep -Fq '<wl_shm_buffer_get_format@plt>' shm-image.asm
grep -Eq 'bl[[:space:]].*<_ZN6QImageC[12]EPKhiiiNS_6Format' shm-image.asm

sudo -n chroot --userspec="$(id -u):$(id -g)" "$sysroot" \
    /usr/bin/strip --strip-unneeded -o "/build/$name" "/build/lib/$name"
cmp <(readelf -x .text "$library") <(readelf -x .text "$sysroot/build/$name")
sudo -n chroot --userspec="$(id -u):$(id -g)" "$sysroot" \
    /lib/ld-linux-aarch64.so.1 --list "/build/$name" > loader.log

python3 - "$stock" "$sysroot/build/$name" <<'PY'
from collections import Counter
from pathlib import Path
import re
import subprocess
import sys

root, candidate = map(Path, sys.argv[1:])
stock = root / 'usr/lib64' / candidate.name
soname = 'libQt5Compositor.so.5'


def readelf(path, option):
    return subprocess.check_output(['readelf', '-W', option, path], text=True)


def check(condition, message):
    if not condition:
        sys.exit(message)


def dynamic(path, tag):
    return re.findall(rf'\({tag}\).*?\[([^]]+)\]', readelf(path, '-d'))


def symbols(path):
    for line in readelf(path, '--dyn-syms').splitlines():
        fields = line.split()
        if len(fields) >= 8 and re.fullmatch(r'\d+:', fields[0]):
            yield fields[2:]


def exports(path):
    return {
        name: (kind, binding, visibility, int(size) if kind in ('OBJECT', 'TLS') else None)
        for size, kind, binding, visibility, index, name, *_ in symbols(path)
        if index != 'UND' and binding != 'LOCAL' and visibility in ('DEFAULT', 'PROTECTED')
    }


def version_needs(path):
    needs = {}
    section = readelf(path, '-V').partition('Version needs section')[2]
    for line in section.splitlines():
        if match := re.search(r'File: (\S+)', line):
            library = match[1]
        if match := re.search(r'Name: (\S+).*Version: (\d+)', line):
            needs[match[2]] = (library, match[1])
    return needs


def version_definitions(path):
    section = readelf(path, '-V').partition('Version definition section')[2]
    return re.findall(r'(?:Flags: (.*?)\s+Index:.*?Name: (\S+)|Parent \d+: (\S+))',
                      section.partition('Version needs section')[0])


for path in (stock, candidate):
    header = readelf(path, '-h')
    for field, value in [('Class', 'ELF64'), ('Data', "2's complement, little endian"),
                         ('Type', 'DYN'), ('Machine', 'AArch64')]:
        check(re.search(rf'^\s*{field}:\s+{re.escape(value)}\b', header, re.M),
              f'{path}: unexpected ELF {field}')
    check(dynamic(path, 'SONAME') == [soname], f'{path}: unexpected SONAME')

needed = dynamic(candidate, 'NEEDED')
stock_needed = dynamic(stock, 'NEEDED')
check(needed == stock_needed,
      f'DT_NEEDED mismatch\nstock: {stock_needed}\nbuilt: {needed}')
check(not dynamic(candidate, 'RPATH|RUNPATH'), 'Unexpected RPATH/RUNPATH')
check(version_definitions(candidate) == version_definitions(stock), 'Version definition mismatch')
versions = set(version_needs(candidate).values())
check(versions == set(version_needs(stock).values()), 'Required dependency symbol versions differ')
libc_versions = {v for _, v in versions if v.startswith('GLIBC_')}
check(libc_versions and all(re.fullmatch(r'GLIBC_\d+(?:\.\d+)+', v) for v in libc_versions),
      f'Unexpected GLIBC versions: {sorted(libc_versions)}')
glibc_max = max(tuple(map(int, v.removeprefix('GLIBC_').split('.'))) for v in libc_versions)
check(glibc_max <= (2, 38, 0), f'GLIBC requirement exceeds 2.38: {glibc_max}')

old_exports, new_exports = exports(stock), exports(candidate)
missing = sorted(old_exports.keys() - new_exports.keys())
extra = sorted(new_exports.keys() - old_exports.keys())
changed = sorted(name for name in old_exports.keys() & new_exports.keys()
                 if old_exports[name] != new_exports[name])
check(not (missing or extra or changed), f'Export mismatch\nmissing: {missing}\n'
      f'extra: {extra}\ntype, binding, visibility or data size changed: {changed}')
print(f'AArch64 ELF64 | SONAME {soname} | {len(needed)} matching DT_NEEDED entries '
      f'| max GLIBC {".".join(map(str, glibc_max))}')
print(f'{len(old_exports)} matching dynamic exports and matching Qt version definitions')
print(f'DT_NEEDED: {", ".join(needed)}')

qml = root / 'usr/lib64/qt5/qml/org/nemomobile/lipstick'
plugins = []
for path in sorted(qml.rglob('*')):
    if path.is_file():
        with path.open('rb') as file:
            if file.read(4) == b'\x7fELF':
                plugins.append(path)
check(qml / 'liblipstickplugin.so' in plugins, 'Missing Lipstick QML plugin')
all_imports = set()
for consumer in [root / 'usr/bin/lipstick', root / 'usr/lib64/liblipstick-qt5.so.0.39.6', *plugins]:
    needs = version_needs(consumer)
    required = set()
    for _, _, _, _, index, name, *version_index in symbols(consumer):
        if index != 'UND':
            continue
        if version_index and (provider := needs.get(version_index[0].strip('()'))):
            if provider[0] == soname:
                required.add(name.replace('@', '@@', 1))
        elif name in old_exports:
            required.add(name)
    check(required <= old_exports.keys(), f'{consumer.name}: stock imports missing from reference')
    check(required <= new_exports.keys(), f'{consumer.name}: missing {required - new_exports.keys()}')
    all_imports.update(required)
    print(f'{consumer.relative_to(root)} | {len(required)} compositor imports matched')
counts = Counter(name.partition('@@')[2] for name in all_imports)
check(counts['Qt_5'] and counts['Qt_5_PRIVATE_API'], 'Expected both Qt ABI versions in the consumer imports')
print(f'{len(all_imports)} distinct imports matched ({counts["Qt_5"]} Qt_5, '
      f'{counts["Qt_5_PRIVATE_API"]} Qt_5_PRIVATE_API)')
PY

cp "$sysroot/build/$name" "$name"
printf 'SHM disassembly: %s/shm-image.asm\n' "$here"
