#!/bin/sh
export COPYFILE_DISABLE=1
set -eu
cd /build
umask 022
ulimit -v 262144
ulimit -t 35
export SOURCE_DATE_EPOCH=1797552000 OMP_NUM_THREADS=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ]
[ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
echo "cpu=$(awk '/Cpus_allowed_list/{print $2}' /proc/self/status)"
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "scope=tmpfs|net=lo|caps=0|sysfs=0|system_bus=0|memory_kib_per_process=$(ulimit -v)"
gcc -dumpmachine
gcc -dumpfullversion
[ "$(gcc -dumpmachine)" = aarch64-meego-linux-gnu ]
[ -s /usr/bin/ld ] && [ -x /usr/bin/ld ]
set -- dbus-gmain/dbus-gmain.c
for unit in src/*.c;do
 case "$unit" in src/usb_moded-util.c|src/usb_moded-appsync-dbus.c)continue;;esac
 set -- "$@" "$unit"
done
[ "$#" = 24 ]
gcc -DSTATIC_CONFIG -D_GNU_SOURCE -DDEBUG -DAPP_SYNC -DMEEGOLOCK -DCONNMAN -DSYSTEMD -DUSE_MER_SSU -DSAILFISH_ACCESS_CONTROL '-DVERSION="0.86.0+mer71"' -I. -Isrc \
 -I/usr/include/dbus-1.0 -I/usr/lib64/dbus-1.0/include -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include \
 -I/usr/include/dsme -I/usr/include/sailfishaccesscontrol -I/usr/include/ssusysinfo \
 -ffile-prefix-map=/build=/usr/src/usb-moded -Os -std=gnu99 -Wall -Wextra -Werror=implicit-function-declaration \
 -fstack-protector-strong -D_FORTIFY_SOURCE=2 -fPIE -pie -Wl,-z,relro,-z,now -Wl,--as-needed \
 "$@" -l:libudev.so.1 -l:libkmod.so.2 -l:libdbus-1.so.3 -l:libssusysinfo.so.1 -l:libdsme.so.0 -l:libsailfishaccesscontrol.so.0 \
 -l:libglib-2.0.so.0 -l:libsystemd.so.0 -pthread -o usb_moded >compiler.log 2>&1 || { sed -n '1,45p' compiler.log;tail -10 compiler.log;exit 52; }
echo "warnings=$(grep -c 'warning:' compiler.log || :)"
grep 'warning:' compiler.log |head -12 || :
strip --strip-unneeded usb_moded
readelf -h usb_moded | grep 'Machine:.*AArch64'
readelf -d usb_moded | grep BIND_NOW
if readelf -d usb_moded |grep -Eq 'RUNPATH|RPATH';then exit 53;fi
for f in usb_moded /usr/sbin/usb_moded;do
 readelf -d "$f" |awk '/NEEDED/{print $NF}'|sort >libs
 if [ -f needed ];then cmp libs needed;else cp libs needed;fi
done
./usb_moded -v
echo 'compiled=1|arch=arm64|units=24|needed=matched'

# Package in the same new sandbox without host RPM state or install actions.
rpmbuild --version
export RPM_BUILD_NCPUS=1
rpmbuild -bb --define '_topdir /build/rpm' --define '_sourcedir /build' \
  --define '_buildhost marble-native' --define '_binary_payload w6.zstdio' \
  --define '_smp_build_ncpus 1' --define 'clamp_mtime_to_source_date_epoch 1' \
  --define 'use_source_date_epoch_as_buildtime 1' usb-modes.spec >/run/pack 2>&1 || {
  tail -26 /run/pack;exit 61
}
cp /build/rpm/RPMS/aarch64/adaptation-marble-usb-modes-0.86.0+mer71-2.aarch64.rpm usb_modes.rpm
rpm -K --nosignature usb_modes.rpm
[ -z "$(rpm -qp --scripts usb_modes.rpm)" ] && [ -z "$(rpm -qp --triggers usb_modes.rpm)" ] ||exit 62
rpm -qp --qf 'rpm=%{NEVRA}\n' usb_modes.rpm
rpm -qlp usb_modes.rpm
rpm -qp --requires usb_modes.rpm |sort
