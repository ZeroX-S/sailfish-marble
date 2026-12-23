#!/bin/sh
# Fixed package inventory only. No service changes and no user settings.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo kernel=$(uname -r)
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
for p in $(rpm -qa --qf '%{NAME}\n' |grep -E '^adaptation-marble-|^droid-config-halium-marble$' |sort -u);do
 rpm -q --qf 'pkg|%{NAME}|%{NEVRA}|%{SIZE}|%{SHA1HEADER}\n' "$p"
 rpm -qR "$p"|grep -E '^(adaptation-marble|kernel|droid-config-halium-marble)' | sed "s/^/requires|$p|/" || :
 rpm -q --qf '[file|%{FILENAMES}|%{FILEMODES:octal}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILEDIGESTS}|%{FILELINKTOS}|%{FILEFLAGS}\n]' "$p" |grep -v -E '^file\|.*\._[^/]+\|' 
 echo "appledouble=$p|$(rpm -ql "$p"|grep -c '/[.]_'||:)"
done
echo end=$(cat /proc/sys/kernel/random/boot_id)
