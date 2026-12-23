#!/system/bin/sh
set -eu

root=$1
archive=$2
mount_helper=$3
"$mount_helper" private
mount -t tmpfs -o size=80m,mode=0755 tmpfs "$root"
tar -xzf "$archive" -C "$root"
for location in system vendor odm product system_ext linkerconfig dev/__properties__ proc; do
    "$mount_helper" ro "/$location" "$root/$location"
done
"$mount_helper" recursive-ro /apex "$root/apex"
mount --bind /dev/binderfs "$root/dev/binderfs"
ln -s binderfs/binder "$root/dev/binder"
ln -s binderfs/hwbinder "$root/dev/hwbinder"
ln -s binderfs/vndbinder "$root/dev/vndbinder"
major=$(stat -c %t /dev/kgsl-3d0)
minor=$(stat -c %T /dev/kgsl-3d0)
mknod -m 600 "$root/dev/kgsl-3d0" c "$((0x$major))" "$((0x$minor))"
mkdir -p "$root/usr/lib/hybris-config"
cp /linkerconfig/ld.config.txt "$root/usr/lib/hybris-config/"

printf '%s\n' 'marble_egl_environment=ready|mode=isolated-chroot-null-platform'
export EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null HYBRIS_ANDROID_SDK_VERSION=35
LD_LIBRARY_PATH=/usr/lib64 HYBRIS_LD_LIBRARY_PATH='' \
    timeout 20 chroot "$root" /usr/bin/egl-init-probe
