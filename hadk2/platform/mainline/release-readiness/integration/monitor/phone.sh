#!/bin/sh
# Isolated observers. No connections to production MCE, DSME or private apps.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
bb=/usr/libexec/marble-official/busybox
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
echo "9cfba2bc73e3c91c4417defc2eb23b9d40bf16aee28a5db4b248af047032147e  $PROBE"|sha256sum -c -
case "$(rpm -q adaptation-marble-mce-memory)" in
 adaptation-marble-mce-memory-0.1-1.aarch64)
  actual=e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640
  modes='old fixed fixed-missing fixed old';;
 adaptation-marble-mce-memory-0.1-2.aarch64)
  actual=93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c
  modes='old live missing live old';;
 *) exit 18;;
esac
echo "$actual  /usr/lib64/mce/modules/marble-mempsi.so" |sha256sum -c -
sha256sum -c - <<'SUM'
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so
18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  /etc/dsme/modules.conf
0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
SUM
state(){
 cat /proc/sys/kernel/random/boot_id
 for p in lipstick pulseaudio mce dsme-server sensorfwd;do pidof "$p" ||return 1;done
 systemctl show marble-halium-camera -p MainPID -p NRestarts
 stat -c '%d:%i' /run/dbus/system_bus_socket
}
[ "$(grep ^CapEff: /proc/$(pidof mce)/status|awk '{print $2}')" = 000000100008002a ]
[ "$(stat -Lc %u:%g:%a /proc/pressure/memory)" = 1000:1000:664 ]
before=$(state)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
w=$(mktemp -d /run/marble-observe.XXXXXXXX)
echo "run=${w##*/}"
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 if grep -Fq "$w/" /proc/self/mountinfo;then exit 71;fi
 rm -rf -- "$w" ||rc=72
 [ "$before" = "$(state)" ] ||rc=73
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
sha256sum -c - <<'SUM'
e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640  v1.so
93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  v2.so
SUM
"$bb" timeout -k 1 6 ./test-memory
for mode in $modes;do
 "$bb" timeout -k 2 22 unshare --mount --propagation private --net --ipc --pid --fork --kill-child /bin/sh "$w/enter.sh" "$mode"
 [ "$before" = "$(state)" ] && [ ! -e "$w/private/usr" ] || exit 41
done
echo "sailfish_test=ready|run=${w##*/}|scope=isolated-installed-mce-dsme|views=5|production_pids=unchanged"
