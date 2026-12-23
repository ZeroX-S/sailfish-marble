#!/bin/bash
set -euo pipefail
if [ -z "${IN_SDK:-}" ];then
 exec /opt/sailfish-hadk/platform/sdks/sfossdk/sdk-chroot -u builder -m all /usr/bin/env IN_SDK=1 /bin/bash "/parentroot$0"
fi
lock=/home/builder/.sailfish-sdk-build.lock
mkdir "$lock"
trap 'rmdir "$lock"' EXIT
cd /home/builder
df -h .
ls -1 /srv/mer/targets
for t in SailfishOS-5.1.0.11-aarch64 bonito53-aarch64;do
 echo "Target=$t"
 sb2 -t "$t" /bin/bash -c '
  for cmd in gcc g++ autoreconf automake libtoolize wayland-scanner pkg-config rpmbuild readelf;do command -v "$cmd" || echo "$cmd=absent";done
  rpm -q gcc gcc-c++ wayland-devel autoconf automake vulkan-headers libtool libhybris glibc-devel || :
  rpm -q --whatprovides droid-hal-devel || :
  pkg-config --modversion wayland-client wayland-server wayland-egl android-headers || :
  rpm --eval "%{_libdir} %{_lib} %{_target_cpu} %{_target_platform}"
  rpm --eval "%reconfigure" |head -5
  cat /etc/sailfish-release |head -4
  gcc -dumpmachine' || true
done
