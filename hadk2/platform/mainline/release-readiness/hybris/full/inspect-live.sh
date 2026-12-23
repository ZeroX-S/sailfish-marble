#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
list=$(rpm -qa --qf '%{NAME}\n'|grep '^libhybris' |sort)
[ "$(echo "$list"|wc -l)" -eq 6 ]
rpm -q --qf 'installed|%{NAME}|%{NEVRA}|%{SHA1HEADER}\n' $list
rpm -V --noscripts $list
rpm -q --whatrequires libhybris|sort |head -18
stat -c '%a %U %G %n' /dev/kgsl-3d0 /dev/dma_heap/system
for f in /usr/libexec/marble-halium-hwc2/egl-probe /run/marble-hwc2*/egl.log;do
 [ -f "$f" ] ||continue
 case "$f" in *.log) grep -E 'marble_adreno_pbuffer=|_egl=ready' "$f" || :;;*)sha256sum "$f";;esac
done
echo egl_runtime_vars
tr '\000' '\n' </proc/$(pidof lipstick)/environ |grep -E '^(HYBRIS_EGLPLATFORM|EGL_PLATFORM|HYBRIS_ANDROID_SDK_VERSION|HYBRIS_LD_LIBRARY_PATH)=' || :
echo end=$(cat /proc/sys/kernel/random/boot_id)
