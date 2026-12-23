#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source_dir=$(realpath "${1:?Qt 5.6.3 git61 source tree required}")
rpms=$(realpath "${2:?verified Sailfish 5.3.0.22 Qt development RPM directory required}")
runtime=$(realpath "${3:?Sailfish 5.3.0.22 runtime root required}")
gpu=$(realpath "${4:?native Mesa staging prefix required}")
output=$(realpath -m "${5:?new build directory required}")
test "$(uname -m)" = aarch64
grep -qx VERSION_ID=5.3.0.22 "$runtime/etc/sailfish-release"
test "$(git -C "$source_dir" rev-parse HEAD)" = 231e11b5870dd3f86a7132849a58c6e352d3a922

patch_file="$platform/qt56-eglfs-kms-marble.patch"
if ! git -C "$source_dir" apply --reverse --check "$patch_file" 2>/dev/null; then
    git -C "$source_dir" apply "$patch_file"
fi

mkdir "$output"
sysroot="$output/sdk"
root="$output/root"
prefix="$root/marble-direct-qt"
mkdir -p "$sysroot" "$prefix/lib" "$prefix/plugins/platforms" \
    "$prefix/plugins/generic" "$prefix/plugins/egldeviceintegrations" "$prefix/bin"
for component in plugin-platform-eglfs plugin-generic-evdev qtcore-devel qtgui-devel qtplatformsupport-devel tools qtdeclarative-qmlscene; do
    files=("$rpms/qt5-$component"-*.aarch64.rpm)
    test "${#files[@]}" -eq 1 && test -f "${files[0]}"
    LD_LIBRARY_PATH="$gpu/lib" "$gpu/bin/bsdtar" -xf "${files[0]}" -C "$sysroot"
done
mtdev=("$rpms"/mtdev-*.aarch64.rpm)
test "${#mtdev[@]}" -eq 1 && test -f "${mtdev[0]}"
LD_LIBRARY_PATH="$gpu/lib" "$gpu/bin/bsdtar" -xf "${mtdev[0]}" -C "$sysroot"

qtlib="$sysroot/usr/lib64"
qtinclude="$sysroot/usr/include/qt5"
eglfs="$source_dir/src/plugins/platforms/eglfs"
kms="$eglfs/deviceintegration/eglfs_kms"
includes=(-I"$qtinclude" -I"$eglfs" -I"$gpu/include" -I"$output" -I"$source_dir/mkspecs/linux-g++")
for module in QtCore QtGui QtPlatformSupport; do
    includes+=(-I"$qtinclude/$module" -I"$qtinclude/$module/5.6.3" \
        -I"$qtinclude/$module/5.6.3/$module")
done
loader="$runtime/lib/ld-linux-aarch64.so.1"
moc=("$loader" --library-path "$runtime/lib64:$runtime/usr/lib64" "$qtlib/qt5/bin/moc")
"${moc[@]}" "${includes[@]}" "$kms/qeglfskmsmain.cpp" -o "$output/qeglfskmsmain.moc"
"${moc[@]}" "${includes[@]}" "$kms/qeglfskmscursor.h" -o "$output/moc_qeglfskmscursor.cpp"

read -r -a drm_flags <<< "$(pkg-config --cflags --libs libdrm libudev)"
g++ -std=c++11 -fPIC -shared -O2 -DQT_NO_DEBUG -DMESA_EGL_NO_X11_HEADERS \
    "${includes[@]}" -I"$kms" -I"$source_dir/src/plugins/platforms" \
    "$kms"/qeglfskms{main,integration,device,screen,cursor}.cpp "$output/moc_qeglfskmscursor.cpp" \
    -Wl,-z,defs -Wl,-rpath-link,"$runtime/usr/lib64" -Wl,-rpath-link,"$gpu/lib" \
    -L"$qtlib" -L"$runtime/usr/lib64" -L"$gpu/lib" \
    -lQt5EglDeviceIntegration -l:libQt5Gui.so.5 -l:libQt5Core.so.5 \
    -lQt5PlatformSupport -lgbm -lEGL "${drm_flags[@]}" \
    -o "$prefix/plugins/egldeviceintegrations/libqeglfs-kms-integration.so"

cp -a "$qtlib"/libQt5EglDeviceIntegration.so* "$prefix/lib/"
cp -a "$qtlib"/libmtdev.so.1* "$prefix/lib/"
install -m 0755 "$qtlib/qt5/plugins/platforms/libqeglfs.so" "$prefix/plugins/platforms/"
install -m 0755 "$qtlib"/qt5/plugins/generic/libqevdev*.so "$prefix/plugins/generic/"
install -m 0755 "$qtlib/qt5/bin/qmlscene" "$prefix/bin/"
cat > "$prefix/kms.json" <<'EOF'
{
  "device": "/dev/dri/card0",
  "hwcursor": false,
  "pbuffers": true,
  "outputs": [
    {"name": "DSI1", "mode": "preferred", "adaptiveRefresh": true}
  ]
}
EOF
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -czf "$output/native-qt-kms.tar.gz" -C "$root" marble-direct-qt
(cd "$output" && sha256sum native-qt-kms.tar.gz > SHA256SUMS)
