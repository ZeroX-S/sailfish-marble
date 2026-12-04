#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-peripherals-p1p2
s=$PWD/sources/device/peripherals/torch
if [ ! -d rpmroot ]; then
    mkdir rpmroot
    for d in usr lib lib64 etc bin sbin; do cp -a "../sfos-5322/rootfs/$d" rpmroot/; done
    mkdir -p rpmroot/tmp rpmroot/dev rpmroot/var/tmp
    mknod -m 666 rpmroot/dev/null c 1 3
    mknod -m 666 rpmroot/dev/urandom c 1 9
fi
mkdir -p rpmroot/rpmbuild/SOURCES pack/rpms
cp torch-build/marble-flashlight "$s/org.sailfish.flashlight.provider.service" rpmroot/rpmbuild/SOURCES/
cp "$s/marble-flashlight.spec" rpmroot/rpmbuild/
chroot rpmroot rpmbuild -bb --define '_topdir /rpmbuild' --define '_build_id_links none' \
    --define '__os_install_post %{nil}' /rpmbuild/marble-flashlight.spec
cp rpmroot/rpmbuild/RPMS/aarch64/marble-flashlight-1.0-1.aarch64.rpm pack/rpms/
