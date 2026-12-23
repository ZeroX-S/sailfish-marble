#!/bin/sh
# Do not bring up a second HWC display. Only release-owned ELF files are inspected.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
echo boot=$boot
rpm -q glibc qt5-qpa-hwcomposer-plugin libhybris
rpm -V --noscripts qt5-qpa-hwcomposer-plugin
bb=/usr/libexec/marble-official/busybox
packages=$(rpm -qa --qf '%{NAME}\n' |grep '^libhybris'|sort)
for name in $packages; do
 rpm -V --noscripts "$name"
 echo "package=$name|verified=1"
 rpm -ql "$name" |while read -r path;do
    case "$path" in /usr/lib64/*.so*|/usr/bin/getprop|/usr/bin/setprop) ;; *)continue;;esac
    if [ -L "$path" ];then
        [ -f "$path" ] || exit 1
        echo "link=$path|$(readlink -f "$path")"
        continue
    fi
    [ -f "$path" ] || exit 1
    failures=0
    result=$("$bb" timeout -k 1 4 ldd -r "$path" 2>&1) || failures=$?
    printf 'elf|%s|%s|%s|%s\n' "$name" "$path" "$(sha256sum "$path" |cut -d' ' -f1)" "$failures"
    printf '%s\n' "$result" |sed -E 's/[[:space:]]*\(0x[a-fA-F0-9]+\)//g;s/^[[:space:]]+//' |grep -Ei 'not found|undefined symbol|failed|error|unresolved|not a dynamic executable|[Bb]ad|cannot|usage:|invalid|unrecognized'|head -26 || :
 done
done
echo =hybris-maps
for n in lipstick jolla-camera maliit-server harbour-audio-diagnostic sensorfwd;do
 p=$(pidof "$n"||:)
 case "$p" in *' '*|'') continue;;esac
 awk -v proc="$n" '$6 ~ /^\/(usr|system|vendor|android|apex|odm|lib64)\// && $6 ~ /(lib[Ee][Gg][Ll]|libGLES|libhwc2|libhybris|libhardware|libsync|libui\.so|libgralloc|gralloc\.|adreno|libgbinder|libdroid|libandroid-properties|hwcomposer|libwayland-egl|libwifi|libvulkan)/ {print "mapped|"proc"|"$5"|"$6}' "/proc/$p/maps" |sort -u
done
echo =properties
for key in ro.build.version.sdk ro.vendor.build.version.sdk ro.product.device ro.hardware.egl ro.vndk.version;do
 printf 'property=%s|' "$key"
 "$bb" timeout -k 1 5 runuser -u defaultuser -- /usr/bin/getprop "$key" </dev/null || echo unavailable
done
echo done
