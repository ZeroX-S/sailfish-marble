#!/bin/sh
# Select shared board assets by RPM ownership only. Do not read user files.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for p in $(rpm -qa --qf '%{NAME}\n'|grep -E '^(droid-config-halium-marble$|adaptation-marble-)'|sort);do
 rpm -q --qf '[%{FILENAMES}|%{FILEMODES:octal}\n]' "$p"
done|awk -F'|' '$2~/^(10|12)/{print $1}'|sort -u|xargs -n 80 rpm -q --whatprovides --qf '%{NAME}\n' 2>/dev/null |grep -v -E '^(droid-config-halium-marble$|adaptation-marble-)'|sort -u|head -20 || :
f=/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc
rpm -qf "$f" --qf 'owner=%{NEVRA}\n[%{FILENAMES}|%{FILEMODES:octal}|%{FILEDIGESTS}|%{FILEUSERNAME}|%{FILEGROUPNAME}\n]' |grep -E '^(owner=|/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc\|)'
sha256sum "$f"
stat -c '%u:%g:%a %n' "$f"
