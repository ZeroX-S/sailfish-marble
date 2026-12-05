#!/bin/sh
# Optional QEMU-only CPU Vulkan device for the existing Sailfish Zink driver.
# No file produced here is staged into the handset package.
set -eu
cd /var/lib/marble-hadk/build-camera-viewfinder
mkdir -p cpu-vulkan
(cd cpu-vulkan && apt-get -o Dir::Cache::pkgcache="" -o Dir::Cache::srcpkgcache="" download \
    mesa-vulkan-drivers libllvm20 patchelf libxcb-randr0 libx11-xcb1 libxcb-dri3-0 \
    libxcb-present0 libxcb-xfixes0 libxcb-sync1 libxshmfence1 && \
    for deb in ./*.deb; do dpkg-deb -x "$deb" extract; done)
d=root/opt/qemu-cpu-vulkan
mkdir -p "$d"
x=cpu-vulkan/extract/usr/lib/aarch64-linux-gnu
cp "$x/libvulkan_lvp.so" "$d/"
while :; do
    out=$(chroot root /lib/ld-linux-aarch64.so.1 --library-path /opt/qemu-cpu-vulkan \
        --list /opt/qemu-cpu-vulkan/libvulkan_lvp.so 2>&1) && break
    lib=$(echo "$out" | sed -n 's/.*error while loading shared libraries: \([^:]*\):.*/\1/p')
    test -n "$lib" || { echo "$out" >&2; exit 1; }
    if [ -e "$x/$lib" ]; then src=$x/$lib; else src=/usr/lib/aarch64-linux-gnu/$lib; fi
    cp -L "$src" "$d/$lib"
done
for lib in "$d"/*.so*; do cpu-vulkan/extract/usr/bin/patchelf --set-rpath '$ORIGIN' "$lib"; done
chroot root /lib/ld-linux-aarch64.so.1 --list /opt/qemu-cpu-vulkan/libvulkan_lvp.so > cpu-vulkan/resolution.txt
sed 's|"library_path": "[^"]*"|"library_path": "/opt/qemu-cpu-vulkan/libvulkan_lvp.so"|' \
    cpu-vulkan/extract/usr/share/vulkan/icd.d/lvp_icd*.json > "$d/lvp.json"
