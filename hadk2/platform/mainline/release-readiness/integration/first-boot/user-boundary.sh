#!/bin/sh
# Numeric roles only. No ACL changes, opening files on removable media, repo addresses, account contents or identifiers.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "uid_min=$(awk '$1=="UID_MIN" {print $2;exit}' /etc/login.defs)"
[ "$(awk '$1=="UID_MIN" {print $2;exit}' /etc/login.defs)" = 100000 ]
echo "default_uid=$(id -u defaultuser)|default_gid=$(id -g defaultuser)"
for g in users privileged mtp;do
 getent group "$g" |awk -F: -v n="$g" '$1==n{print "group="n"|gid="$3"|default_member="($4~/(^|,)defaultuser(,|$)/?1:0)}'
done
id -G defaultuser | awk -v mtp="$(getent group mtp|cut -d: -f3)" '{for(i=1;i<=NF;i++){if ($i==mtp)found++}}END{print "mtp_nss="found+0}'
rpm -q --qf 'package=%{NEVRA}|%{SHA1HEADER}\n' buteo-mtp-qt5 jolla-common-configurations user-managerd ssu-sysinfo
for f in /usr/lib/oneshot.d/groupadd-user.later /usr/bin/groupadd-user /usr/lib/oneshot.d/ssu-update-repos /usr/share/ssu/board-mappings.d/10-marble.ini /usr/bin/ssu-sysinfo /usr/bin/ssu;do sha256sum "$f";done
echo "fresh_system=$([ -e /.bootstrap ] && echo bootstrap ||echo normal)"
for x in /usr/lib/systemd/system/oneshot-root.service /usr/lib/systemd/system/oneshot-root-late.service /usr/lib/systemd/system/systemd-user-sessions.service;do
 [ -f "$x" ] && grep -E '^(Before|After|Requires)=' "$x" | sed "s|^|unit=${x##*/} |"
done
for x in /etc/zypp/repos.d/*.repo;do
 [ -f "$x" ] && [ ! -L "$x" ] ||continue
 awk -F= '/^\[.*\]$/{tag="unrecognized"; if ($0~/^\[(jolla|adaptation|apps|hotfixes|hotfix|adaptation0|store)\]$/) tag=$0}
 /^enabled=/{en=$2} /^gpgcheck=/{sig=$2} /^baseurl=/{scheme=($2~/^ssu:/?"ssu":($2~/^https:/?"https":($2~/^plugin:/?"plugin":($2~/^http:/?"http":"other"))))}
 END{print "repo="tag"|enabled="en"|check="sig"|scheme="scheme}' "$x"
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
