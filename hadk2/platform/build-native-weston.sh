#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

source_dir=$(realpath "${1:?Weston 10.0.1 source directory required}")
output=$(realpath -m "${2:?new build and staging directory required}")
jobs=${3:-2}
renderer=${4:-pixman}
[[ $(uname -s) == Linux && $(uname -m) == aarch64 && "$jobs" =~ ^[1-9][0-9]*$ ]]
case "$renderer" in
    pixman) renderer_gl=false ;;
    gl) renderer_gl=true ;;
    *) printf 'Unsupported Weston renderer: %s\n' "$renderer" >&2; exit 2 ;;
esac
grep -Fq "version: '10.0.1'" "$source_dir/meson.build"
mkdir -p "$output"
drm_patch="$(dirname "$(realpath "$0")")/weston10-drm-plane-formats.patch"
if ! patch --dry-run --silent --reverse --directory="$source_dir" -p1 < "$drm_patch"; then
    patch --silent --forward --directory="$source_dir" -p1 < "$drm_patch"
fi
if [[ "$renderer_gl" == true ]]; then
    prime_patch="$(dirname "$(realpath "$0")")/weston10-kms-prime-import.patch"
    if ! patch --dry-run --silent --reverse --directory="$source_dir" -p1 < "$prime_patch"; then
        patch --silent --forward --directory="$source_dir" -p1 < "$prime_patch"
    fi
    linear_patch="$(dirname "$(realpath "$0")")/weston10-kms-linear-scanout.patch"
    if ! patch --dry-run --silent --reverse --directory="$source_dir" -p1 < "$linear_patch"; then
        patch --silent --forward --directory="$source_dir" -p1 < "$linear_patch"
    fi
fi

setup=(meson setup)
if [[ -f "$output/build/build.ninja" ]]; then setup+=(--reconfigure); fi
"${setup[@]}" "$output/build" "$source_dir" --prefix=/marble-native-weston --libdir=lib \
    --buildtype=release -Dbackend-default=drm -Dbackend-drm=true \
    -Dbackend-headless=true -Dbackend-rdp=false -Dbackend-wayland=false -Dbackend-x11=false \
    -Dbackend-drm-screencast-vaapi=false -Drenderer-gl="$renderer_gl" -Dlauncher-libseat=true \
    -Dlauncher-logind=false -Ddeprecated-weston-launch=false -Ddeprecated-wl-shell=true \
    -Dsystemd=false -Dpipewire=false -Dremoting=false -Dscreenshare=false -Dxwayland=false \
    -Dshell-desktop=false -Dshell-fullscreen=false -Dshell-ivi=false -Dshell-kiosk=true \
    -Dcolor-management-colord=false -Dcolor-management-lcms=false -Dimage-jpeg=false \
    -Dimage-webp=false -Ddemo-clients=false -Dsimple-clients='[]' -Dtools='[]' \
    -Dtest-gl-renderer=false -Dtest-junit-xml=false -Dwcap-decode=false -Ddoc=false
ninja -C "$output/build" protocol/weston-screenshooter-client-protocol.h
meson compile -C "$output/build" -j "$jobs"
DESTDIR="$output/root" meson install -C "$output/build" --no-rebuild

prefix="$output/root/marble-native-weston"
seatd=$(command -v seatd)
install -m 0755 "$seatd" "$prefix/bin/seatd"
if [[ -d /usr/share/libinput ]]; then cp -a /usr/share/libinput "$prefix/share/"; fi
drm="$prefix/lib/libweston-10/drm-backend.so"
shell="$prefix/lib/weston/kiosk-shell.so"
targets=("$prefix/bin/weston" "$prefix/bin/seatd" "$drm" "$shell")
if [[ "$renderer_gl" == true ]]; then
    targets+=("$prefix/lib/libweston-10/gl-renderer.so")
fi
for target in "${targets[@]}"; do
    test -s "$target"
    LD_LIBRARY_PATH="$prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "$target"
done > "$output/needed-libraries.log"
! grep -Fq 'not found' "$output/needed-libraries.log"

awk '$2 == "=>" && $3 ~ /^\// {print $1, $3}' "$output/needed-libraries.log" |
    LC_ALL=C sort -u |
    while read -r name path; do
        case "$name" in
            libc.so.6|libm.so.6|libpthread.so.0|libdl.so.2|librt.so.1|libstdc++.so.6|libgcc_s.so.1) continue ;;
        esac
        if [[ ! -e "$prefix/lib/$name" ]]; then install -m 0755 "$path" "$prefix/lib/$name"; fi
    done
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -czf "$output/marble-native-weston.tar.gz" -C "$output/root" marble-native-weston
sha256sum "$output/marble-native-weston.tar.gz"
