#!/bin/sh
# Count already logged decision markers. Never open the user's mail or account databases.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -qf /usr/bin/qmf-accountscheck
rpm -V --noscripts libqmfmessageserver1-qt5
sha256sum /usr/bin/qmf-accountscheck
for f in /usr/lib/systemd/user/messageserver5*.service; do
 [ -f "$f" ] ||continue
 sha256sum "$f"
 grep -E '^(After|Requires|BindsTo|ExecStart|Type|SuccessExitStatus|RemainAfterExit|Before)=' "$f" ||:
done
/usr/libexec/marble-official/busybox timeout -k 1 6 journalctl -b --no-pager -o cat _EXE=/usr/bin/qmf-accountscheck|awk '
 /QMF accounts check/{q++}
 /[Nn]o .*account|[Ff]ound 0 account|[Nn]umber.*account.*[:=] 0/{n++}
 /[Ee]rror|[Ff]ail|[Dd]enied|[Uu]nable/{e++}
 END{printf "records=%d|qmf=%d|empty=%d|errors=%d\n",NR,q,n,e}'
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
