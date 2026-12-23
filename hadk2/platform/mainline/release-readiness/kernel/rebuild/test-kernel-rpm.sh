#!/bin/sh
# Safe default: simulated on production, temporary tmpfs root only for install.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
v=7.2.8-marble-hadk1
p=kernel-adaptation-halium-marble-hadk1
bb=/usr/libexec/marble-official/busybox
boot=$(cat /proc/sys/kernel/random/boot_id)
echo boot="$boot"
[ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "b732c681cc6e8a81ff3269460d9ba21f572d52960975697da47177d0ea12420a  $PROBE"|sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' "$PROBE")" = "$p-7.2.8-1.aarch64" ]
[ "$(rpm -qpl "$PROBE"|wc -l)" -eq 1818 ]
[ "$(rpm -qpl "$PROBE"|grep -Ec '[.]ko$')" -eq 1393 ]
[ -z "$(rpm -qp --scripts "$PROBE")" ]
[ -z "$(rpm -qp --triggers "$PROBE")" ]
rpm -K --nosignature "$PROBE"
state(){
 for n in lipstick pulseaudio sensorfwd mce dsme-server;do pidof "$n" ||return 1;done
 systemctl show marble-halium-camera.service -p MainPID -p NRestarts
 cat /proc/sys/kernel/random/boot_id /sys/module/snd_soc_aw88261/version
}
unchanged(){
 [ "$(uname -r)" = 7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || return 1
 if rpm -q "$p" >/dev/null;then return 1;fi
 for dir in "/lib/modules/$v" "/usr/lib/modules/$v" "/usr/lib/marble-kernel/$v";do
   [ ! -e "$dir" ] && [ ! -L "$dir" ] ||return 1
 done
 [ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
}
unchanged
before=$(state)
[ "$(awk '$1=="MemAvailable:"{print $2}' /proc/meminfo)" -gt 2200000 ]
[ "$(df -Pk /run|tail -1|awk '{print $4}')" -gt 512000 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
"$bb" timeout -k 2 30 rpm -ivh --test "$PROBE"
echo production_transaction=simulation_pass
w=$(mktemp -d /run/marble-kernel-rpm.XXXXXXXX)
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 rm -rf -- "$w"
 unchanged || rc=81
 [ "$before" = "$(state)" ] ||rc=82
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
db(){
 [ -n "$w" ] && [ "$w" = "$PWD" ] && [ "$(findmnt -rn -o FSTYPE --target "$w")" = tmpfs ]||exit 33
 "$bb" timeout -k 2 35 rpm --root "$w" "$@"
}
db --initdb
db -i "$PROBE"
db -V --noscripts "$p"
[ "$(find "lib/modules/$v" -type f -name '*.ko'|wc -l)" -eq 1393 ]
[ "$(readlink "usr/lib/modules/$v")" = "../../../lib/modules/$v" ]
[ -f "usr/lib/modules/$v/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko" ]
[ "$(stat -c %i "usr/lib/modules/$v/kernel/net/netfilter/xt_TCPMSS.ko")" != "$(stat -c %i "usr/lib/modules/$v/kernel/net/netfilter/xt_tcpmss.ko")" ]
echo "9fc82eb036dbf5b62a1faea124f913aab0e212a6554cd34e3e24b474e349559b  usr/lib/marble-kernel/$v/Image"|sha256sum -c -
"$bb" sha256sum -s -c "usr/lib/marble-kernel/$v/SHA256SUMS"
echo "temporary_root=verified|modules=1393|case_distinct=pass"
db -e --test "$p"
db -e "$p"
[ ! -e "lib/modules/$v" ] && [ ! -L "usr/lib/modules/$v" ] && [ ! -e "usr/lib/marble-kernel/$v" ]||exit 40
[ "$(db -qa|wc -l)" -eq 0 ]
echo "erase=pass|phone_install=0|module_insertion=0|device_boot=0"
