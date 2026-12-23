#!/bin/sh
# ACTION=check is the default. Production paths are exclusive to these RPMs.
# No restart, service operations, signals, boot writes or package replacements.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
case ${ACTION:-check} in check|install|remove) ;; *) exit 2;; esac
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|action=${ACTION:-check}"
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
m=adaptation-marble-mce-memory-0.1-1.aarch64
t=adaptation-marble-dsme-temperature-0.1-1.aarch64
v=adaptation-marble-gst-iris-1.28.6-1.aarch64
bb=/usr/libexec/marble-official/busybox
w=$(mktemp -d /run/marble-rc1.XXXXXXXX)
cd "$w"
changed=0
undo(){
 set --
 for p in "$m" "$t" "$v";do if rpm -q "$p" >/dev/null;then set -- "$@" "$p";fi;done
 if [ "$#" -gt 0 ];then
  rpm -e --test "$@" && "$bb" timeout -k 4 35 rpm -ev "$@"||return 1
 fi
 while read -r f;do [ ! -e "$f" ] && [ ! -L "$f" ] || return 1;done <paths
}
cleanup(){
 rc=$?
 trap - EXIT INT HUP TERM
 if [ "$changed" = 1 ];then
  echo abort_restore=begin
  if undo;then echo restore=pass;else echo restore=failed;rc=90;fi
 fi
 cd /
 rm -rf -- "$w"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM
tar -xf "$PROBE"
printf '%s  %s\n' \
 2b5051ac1af0f13d99546c614f241a42948a7021e853b90f3cb5c16a7e1fed1f "$m.rpm" \
 a747e1847e1dd53927449e1da77b23319507a80ea411ea26202454419a46b0a4 "$t.rpm" \
 e2720a6dc1f9491db6e1ef23032d23299ba43c9e472303a6a50f4d07bd940b78 "$v.rpm"|sha256sum -c -
rpm -K --nosignature "$m.rpm" "$t.rpm" "$v.rpm"
rpm -qpl "$m.rpm" "$t.rpm" "$v.rpm" >paths
[ "$(wc -l <paths)" = 7 ]
health(){
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
 [ "$(cat /sys/module/snd_soc_aw88261/version)" = r56.aw88263s5-uls ]
 [ "$(cat /sys/module/snd_soc_aw88261/parameters/marble_top_legacy)" = Y ]
 for f in /sys/fs/ext4/*/errors_count;do [ "$(cat "$f")" = 0 ];done
 for u in mce dsme sensorfwd marble-halium-hwc2-session marble-halium-camera marble-halium-audio-prepare droid-hal-init sshd.socket;do
  systemctl is-active --quiet "$u"
 done
 rpm -V --noscripts dsme mce gstreamer1.0-plugins-good adaptation-marble-native-aw88263s adaptation-marble-iris-firmware-path adaptation-marble-ssu-devices adaptation-marble-halium-official-std
 [ "$(ssu-sysinfo -f|wc -l)" -eq 22 ]
}
ids(){
 for n in mce dsme-server sensorfwd pulseaudio lipstick; do
  pid=$(pidof "$n")
  echo "$n=$pid"
 done
 systemctl show marble-halium-camera.service -p MainPID
}
files(){
 (cd "$1";sha256sum -c - <<'HASH'
e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640  usr/lib64/mce/modules/marble-mempsi.so
87f225f6ca05179e05f0829525a76c7e07b50a734b7ed7c53b46cf91b863e00b  etc/mce/93-marble-memory.ini
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  usr/lib64/dsme/marble-thermal.so
18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  etc/dsme/modules.conf
102cb311a175656f93a17168f98eddc7e42e68857426a7ddce8e822fe6ae8de5  usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
HASH
 )
}
if [ "${ACTION:-check}" = remove ];then
 files /
 rpm -V --noscripts "$m" "$t" "$v"
 undo
 echo restored_on_disk=1
 exit 0
fi
health
ids >oldpids;cat oldpids
sha256sum -c - <<'HASH'
383be4de11a221bfbca76b6735c85dd4595c8aa02500f2d9879863dcdf8201ae  /etc/mce/10mce.ini
0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce
2ff6e626e60e620f8b52663b3f6a4e35e33752a74049f29bd111ffa08b6bd42f  /usr/lib64/dsme/startup.so
02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe  /usr/lib64/dsme/thermalmanager.so
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
35ed6346a4da397373952f8da5d15f1adc39c9051b2c4a99e4c4d6c7262edda3  /usr/lib64/gstreamer-1.0/libgstvideo4linux2.so
HASH
for p in "$m" "$t" "$v"; do
 [ "$(rpm -qp --qf '%{NEVRA}' "$p.rpm")" = "$p" ]
 if rpm -q "${p%-*-*}" >/dev/null;then exit 5;fi
done
while read -r f;do [ ! -e "$f" ] && [ ! -L "$f" ] || exit 6;done <paths
rpm -Uvh --test "$m.rpm" "$t.rpm" "$v.rpm"
mkdir trial
rpm --root "$w/trial" --initdb
rpm --root "$w/trial" -i --nodeps --noscripts --notriggers "$m.rpm" "$t.rpm" "$v.rpm"
files trial
[ "$(grep '^Modules=' /etc/mce/10mce.ini)marble-mempsi;" = "$(grep '^Modules=' trial/etc/mce/93-marble-memory.ini)" ]
[ "$(grep -h '^Modules=' /etc/mce/*.ini|wc -l)" = 1 ]
grep -vFx marble-thermal.so trial/etc/dsme/modules.conf |sort >expected
awk '$6 ~ "/dsme/.*[.]so$" {sub("^.*/","",$6);if ($6!="startup.so") print $6}' /proc/$(pidof dsme-server)/maps |sort -u >actual
cmp actual expected
[ "$(wc -l <actual)" = 21 ]
rpm --root "$w/trial" -e --noscripts --notriggers "$m" "$t" "$v"
while read -r f;do [ ! -e "$w/trial$f" ] || exit 8;done <paths
ids |cmp - oldpids
echo 'preflight=pass|prior_dsme_modules=21|prior_mce_modules=23|private_install_remove=pass'
if [ "${ACTION:-check}" = check ];then exit 0;fi
changed=1
"$bb" timeout -k 4 32 rpm -Uvh "$m.rpm" "$t.rpm" "$v.rpm"
files /
rpm -V --noscripts "$m" "$t" "$v"
rpm -e --test "$m" "$t" "$v"
health
ids |cmp - oldpids
changed=0
echo 'installed=3|rpm_erase_test=pass|services_restarted=0|production_gst=unchanged|activation=pending'
