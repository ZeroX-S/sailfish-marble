#!/bin/sh
# Inventory only service declarations and startup edges. Use one awk per
# directory to avoid spawning one shell pipeline per .rc file.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
/usr/libexec/marble-official/busybox timeout -k 1 13 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
set -eu
export PATH=/system/bin
getprop |sed -n 's/^\[init\.svc\.\([^]]*\)\]: \[\([^]]*\)\]/svc=\1|\2/p'|sort
for dir in /system/etc/init/hw /system/etc/init /system_ext/etc/init /vendor/etc/init /odm/etc/init /product/etc/init /apex/*/etc/init;do
 [ -d "$dir" ] ||continue
 set -- "$dir"/*.rc
 [ -f "$1" ] ||continue
 if [ "$dir" = /system/etc/init/hw ];then set -- /system/etc/init/hw/init.rc /system/etc/init/hw/init.zygote64_32.rc;fi
 awk '
 function closeentry(){if(service!=""){print "rule="service"|"bin"|"classes"|"disabled"|"oneshot"|"override"|"fail"|"iface"|"src;service=""}}
 FNR==1 {closeentry();trigger="";print "unit_file="FILENAME}
 $1~/^#/ || NF==0 {next}
 $1=="service" || $1=="on" || $1=="import" {closeentry();trigger=""}
 $1=="on" {trigger=$2;for(i=3;i<=NF && $i!~/^#/;i++)trigger=trigger" "$i;next}
 $1=="service" {service=$2;bin=$3;classes="default";disabled=0;oneshot=0;override=0;fail=0;iface=0;src=FILENAME;next}
 service!="" && $1=="class" {classes=$2;for(i=3;i<=NF && $i!~/^#/;i++)classes=classes","$i;next}
 service!="" && $1=="disabled" {disabled=1}
 service!="" && $1=="oneshot" {oneshot=1}
 service!="" && $1=="override" {override=1}
 service!="" && ($1=="critical" || $1=="reboot_on_failure") {fail=1}
 service!="" && $1=="interface" {iface++}
 trigger!="" && $1~/^(enable|start|restart|exec_start|class_start|class_start_post_data|trigger|interface_start|class_restart)$/ {print "launch="trigger"@"$1"@"$2"@"FILENAME}
 trigger!="" && $1~/^(exec|exec_background)$/ {for(i=2;i<=NF;i++)if($i=="--"){print "execute="trigger"@"$1"@"$(i+1)"@"FILENAME;break}}
 $1=="import" {print "import="FILENAME"@"$2}
 END {closeentry()}' "$@"
done
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
