#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for p in /usr/libexec/droid-hybris /usr/libexec/droid-hybris/system /usr/libexec/droid-hybris/system/lib64 /usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so /vendor/lib64/egl/eglSubDriverAndroid.so;do
 if [ -e "$p" ] || [ -L "$p" ];then stat -c '%F|%n|%a|%U:%G' "$p"; rpm -qf "$p"||:;else echo "absent=$p";fi
done
ls /vendor/lib64/egl |head -16
