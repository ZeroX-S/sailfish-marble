#!/bin/sh
# Do not change a USB mode, bind a gadget or request access to any media.
set -eu
export LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
systemctl show usb-moded -p ActiveState -p MainPID -p Result -p NRestarts
echo "ssh=$(systemctl is-active sshd.socket)"
rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' | grep -Ei '^(usb-moded|buteo.*mtp|lib.*mtp|adaptation-marble-.*usb|droid-config)' | sort
for p in /sys/class/udc/*/state /sys/class/udc/*/current_speed /sys/class/usb_role/*/role /sys/kernel/config/usb_gadget/*/UDC;do
 [ -r "$p" ] || continue
 echo "attribute=$p|$(cat "$p")"
done
for p in /sys/kernel/config/usb_gadget/*/functions/* /sys/kernel/config/usb_gadget/*/configs/*/* /dev/usb-ffs/mtp /dev/mtp_usb /dev/mtp /dev/ffs-mtp;do
 [ -e "$p" ] || continue
 stat -c 'file=%n|mode=%a|owner=%U|group=%G|type=%F' "$p"
done
echo "functionfs_available=$(grep -wc functionfs /proc/filesystems || :)"
echo "functionfs_mounted=$(grep -c ' functionfs ' /proc/mounts || :)"
systemctl list-unit-files --no-legend |grep -Ei 'usb-moded|[.-]mtp|^mtp|adbd' || :
for p in /etc/usb-moded/*.ini /etc/usb-moded/*/*.ini /usr/lib/usb-moded/*.ini /usr/lib/usb-moded/*/*.ini /usr/lib/systemd/user/*mtp* /usr/lib/systemd/system/*mtp* /usr/bin/*mtp* /usr/libexec/*mtp*;do
 [ -f "$p" ] || continue
 printf 'owner=%s|file=%s\n' "$(rpm -qf "$p" --qf '%{NAME}' 2>/dev/null||:)" "$p"
done
command -v usb_moded_util || :
command -v usb-moded-util || :
if command -v busctl >/dev/null;then
 busctl --system --no-pager introspect --list com.meego.usb_moded /com/meego/usb_moded 2>/dev/null | grep -E 'method.*|get_mode|_list' |head -42 || :
fi
echo "mtp_processes=$(pidof mtp_service |wc -w)"
echo "adbd_processes=$(pidof adbd |wc -w)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
