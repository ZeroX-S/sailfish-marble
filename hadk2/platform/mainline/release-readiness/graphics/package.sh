#!/bin/bash
export COPYFILE_DISABLE=1
# Private, non-default renderer. No system library, config, boot or unit edits.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PYTHONHASHSEED=0 LC_ALL=C SOURCE_DATE_EPOCH=1797552000 TZ=UTC OMP_NUM_THREADS=1
p=$PWD
[[ "$p" = /var/tmp/marble-kabi.*/frames/turnip ]]
build=${1:?existing build}
dest=${2:?fresh output}
[[ "$build" =~ ^stack[0-9]+$ && "$dest" =~ ^rpm[0-9]+$ ]]
[ ! -e "$dest" ]
mkdir "$dest"
out=$PWD/$dest
w=$(mktemp -d "$p/rpm-build.XXXXXXXX")
trap 'rm -rf -- "$w"' EXIT
export PYTHONPATH=$p/$build/mesonlib
(
 cd "$build"
 ninja -C build -j1 src/gbm/backends/dri/dri_gbm.so src/freedreno/vulkan/freedreno_icd.aarch64.json
 DESTDIR=$w/install python3 -m mesonbuild.mesonmain install -C build --tags runtime --no-rebuild
)
prefix=/usr/libexec/marble-turnip
lib=$w/payload$prefix/lib
mkdir -p "$lib/dri"
for soname in libEGL.so.1 libGLESv2.so.2 libgbm.so.1 libgallium-26.1.0.so libvulkan_freedreno.so;do
 file=$w/install$prefix/lib/$soname
 [ -f "$file" ]
 readelf -d "$file" |grep -F "(SONAME)"|grep -Fq "[$soname]"
 install -m755 "$file" "$lib/$soname"
done
echo '1384294a60185c780fb324dfa87fc3367bdd6e4f71a8307a52c329ca2bcafe0a  ../mesa/libvulkan.so.1' |sha256sum -c -
install -m755 ../mesa/libvulkan.so.1 "$lib/libvulkan.so.1"
mkdir -p "$w/payload$prefix/licenses"
cp "$build/mesa-26.1.0/docs/license.rst" "$w/payload$prefix/licenses/Mesa.rst"
cp "$build"/mesa-26.1.0/licenses/{MIT,Apache-2.0,BSL-1.0,SGI-B-2.0} "$w/payload$prefix/licenses/"
grep -Fq '1.4.348' "$build/build/src/freedreno/vulkan/freedreno_icd.aarch64.json"
printf '{"file_format_version":"1.0.1","ICD":{"api_version":"1.4.348","library_arch":"64","library_path":"%s/lib/libvulkan_freedreno.so"}}\n' "$prefix" > "$w/payload$prefix/turnip.json"
cat > "$w/payload$prefix/wayland-client.env" <<'ENV'
# Explicit, per-process selection only. This is not for HWC or Android HALs.
export LD_LIBRARY_PATH=/usr/libexec/marble-turnip/lib
export EGL_PLATFORM=wayland
export VK_DRIVER_FILES=/usr/libexec/marble-turnip/turnip.json
export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
export MESA_SHADER_CACHE_DISABLE=true
export MESA_VK_WSI_DEBUG=sw
export GALLIUM_DRIVER=zink
export MESA_LOADER_DRIVER_OVERRIDE=zink
export LIBGL_DRIVERS_PATH=/usr/libexec/marble-turnip/lib/dri
ENV
chmod 644 "$w/payload$prefix"/{turnip.json,wayland-client.env,licenses/*}
find "$w/payload" -type d -exec chmod 755 {} +
(cd "$w/payload$prefix";sha256sum lib/*.so* licenses/* turnip.json wayland-client.env) > "$out/files.sha256"
cp "$out/files.sha256" "$w/payload$prefix/SHA256SUMS"
chmod 644 "$w/payload$prefix/SHA256SUMS"
for f in "$lib"/lib*;do
 readelf -h "$f"|grep -q AArch64
 if readelf -d "$f"|grep -qE 'TEXTREL|RPATH|RUNPATH';then echo "unexpected ELF search path $f";exit 3;fi
 /usr/lib/rpm/elfdeps --requires "$f" >> "$w/requires"
 /usr/lib/rpm/elfdeps --provides "$f" >> "$w/provides"
done
sort -u "$w/requires" > "$out/all-needs"
sort -u "$w/provides" > "$out/private-sonames"
comm -23 "$out/all-needs" "$out/private-sonames" > "$out/requires"
grep -Fxq 'libEGL.so.1()(64bit)' "$out/private-sonames"
grep -Fxq 'libdrm.so.2()(64bit)' "$out/requires"
grep -Fxq 'libwayland-client.so.0()(64bit)' "$out/requires"
[ "$(wc -l < "$out/files.sha256")" = 13 ]
name=adaptation-marble-private-turnip
pkg=$name-26.1.0-2.aarch64
{
 cat <<'SPEC'
Name: adaptation-marble-private-turnip
Summary: Private AArch64 Wayland renderer for Marble KGSL
Version: 26.1.0
Release: 2
License: Multiple
ExclusiveArch: aarch64
AutoReqProv: no
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
SPEC
 sed 's/^/Requires: /' "$out/requires"
 cat <<'SPEC'
%description
Local engineering candidate for isolated per-application tests. Provides no
system-wide graphics library, Wayland compositor, or Vulkan registration.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files
/usr/libexec/marble-turnip
SPEC
} > "$out/turnip.spec"
find "$w/payload" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
rpmbuild -bb --define "_topdir $w/rpm" --define "_sourcedir $w" --define '_buildhost marble-hadk' --define '_binary_payload w6.zstdio' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' "$out/turnip.spec"
file=$w/rpm/RPMS/aarch64/$pkg.rpm
rpm -K --nosignature "$file"
[ "$(rpm -qp --qf '%{NEVRA}' "$file")" = "$pkg" ]
[ -z "$(rpm -qp --scripts "$file")" ] && [ -z "$(rpm -qp --triggers "$file")" ] ||exit 7
rpm -qp --provides "$file" > "$out/provides"
if grep -v "^$name" "$out/provides";then exit 8;fi
rpm -qpl "$file" >"$out/paths"
if grep -vE '^/usr/libexec/marble-turnip(/|$)' "$out/paths";then exit 9;fi
[ "$(wc -l < "$out/paths")" -eq 18 ]
cp "$file" "$out/"
(cd "$out";sha256sum *.rpm >SHA256SUMS;cat SHA256SUMS)
echo 'turnip_rpm=verified|directories=4|files=14|default_provider_changes=0'
