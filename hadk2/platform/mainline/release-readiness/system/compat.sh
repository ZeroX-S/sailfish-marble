#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
sha256sum /usr/lib64/dsme/startup.so /usr/lib64/gstreamer-1.0/libgstvideo4linux2.so /usr/lib64/mce/modules/mempressure.so /usr/lib64/dsme/thermalmanager.so
for n in dsme-server mce;do
 awk -v n="$n" '$6 ~ "/(dsme|mce/modules)/.*\\.so$" {print n"="$6}' /proc/$(pidof "$n")/maps|sort -u
done
for f in /etc/dsme/modules.conf /etc/mce/93-marble-memory.ini /var/lib/environment/dsme /usr/lib64/dsme/marble-thermal.so /usr/lib64/mce/modules/marble-mempsi.so;do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 1;done
for f in /etc/mce/*;do [ -f "$f" ]||continue; grep -E '^[[:space:]]*Modules[[:space:]]*=' "$f" ||:;done
rpm -V --noscripts dsme mce gstreamer1.0-plugins-good || :
rpm -qf /usr/lib64/gstreamer-1.0/libgstvideo4linux2.so
rpm -qa --qf '[%{=NAME}|%{TRANSFILETRIGGERNAME}\n]' |grep -E '(/lib64(/mce|/dsme|/gstreamer)|/etc/(dsme|mce)|/lib64/$)'|head -16||:
grep -E '^(DSME_MODULES_|[A-Za-z]+.*memory)' /etc/dsme/*.conf /etc/mce/*.conf 2>/dev/null|head -4 || :
