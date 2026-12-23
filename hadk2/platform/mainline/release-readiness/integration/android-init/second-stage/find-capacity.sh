#!/bin/sh
set -eu
[ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
export LC_ALL=C
bb=/usr/libexec/marble-official/busybox
file=vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so
for root in /run/marble-halium/root /proc/1445/root;do
 [ ! -L "$root/$file" ]
 echo "796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08  $root/$file"|sha256sum -c -
 stat -Lc 'provider=%d:%i|mode=%u:%g:%a|bytes=%s' "$root/$file"
 for p in vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml;do
   sha256sum "$root/$p"
 done
done
fn=/run/marble-halium/root/$file
src=/sys/class/power_supply/battery/capacity
dst=/dev/marble-health-qcom-battmgr-capacity
echo "lengths=${#src}:${#dst}"
od -An -v -tu1 "$fn" |awk -v needle="$src" '
function val(o,n,   a,k){a=0;for(k=o+n-1;k>=o;k--)a=a*256+b[k];return a}
function str(o,   s,k){s="";for(k=o;k<len&&b[k]&&k-o<100;k++)s=s sprintf("%c",b[k]);return s}
{for(i=1;i<=NF;i++)b[len++]=$i}
END{
  head=val(40,8);size=val(58,2);num=val(60,2);strtab=val(head+size*val(62,2)+24,8)
  for(j=0;j<num;j++){
    ptr=head+size*j;nm=str(strtab+val(ptr,4))
    if(nm==".rodata"){start=val(ptr+24,8);stop=start+val(ptr+32,8);print "section=" nm "|file_range=" start ".." stop "|flags=" val(ptr+8,8)}
  }
  for(i=0;i<len;i++)if(b[i]==47&&str(i)==needle){
    ++n;print "match=" i "|pre="b[i-1]"|terminator="b[i+length(needle)]"|in_rodata="(i>=start&&i+length(needle)<stop)
  }
  exit (n!=1)
}'
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
