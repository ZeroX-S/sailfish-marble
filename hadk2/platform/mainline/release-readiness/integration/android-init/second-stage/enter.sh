#!/bin/sh
set -eu
r=$1
case "$r" in /run/mbl-estage.????????/ram/stage2);;*)exit 41;;esac
[ "$$" = 1 ] && [ "$PWD" = "$r" ] && [ "$(stat -c %u:%g .)" = 500000:500000 ]
[ "$(findmnt -rn -o FSTYPE --mountpoint "$r")" = tmpfs ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
mount -t proc -o nosuid,nodev,noexec proc proc
for k in proc/sys proc/sysrq-trigger;do
 mount --bind "$k" "$k"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$k"
done
for key in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do
 [ "$(findmnt -nro FSTYPE --target "local-kernel/$key")" = tmpfs ]
 mount --bind "local-kernel/$key" "proc/sys/$key"
 [ "$(stat -Lc %d:%i "local-kernel/$key")" = "$(stat -Lc %d:%i "proc/sys/$key")" ]
 [ "$(stat -Lc %d "local-kernel/$key")" != "$(stat -Lc %d "/proc/sys/$key")" ]
done
for key in cmdline bootconfig;do
 if [ -e "proc/$key" ];then mount --bind "local-kernel/$key" "proc/$key";mount -o remount,bind,ro "proc/$key";fi
done
# Map no host administrator IDs. Retain namespace-local mount permission for APEX only.
ulimit -c 0
ulimit -n 2048
ulimit -t 14
ulimit -f 4096
pivot_root . .prior
cd /
/bin/busybox umount -l /.prior
/bin/busybox rmdir /.prior
export PATH=/usr/sbin:/usr/bin:/bin
exec /usr/bin/unshare --map-users=0:500000:65536 --map-groups=0:500000:65536 --setuid 0 --setgid 0 --mount --propagation private --uts --ipc --net \
 /usr/sbin/capsh --drop=cap_block_suspend,cap_wake_alarm,cap_sys_boot,cap_sys_module,cap_sys_rawio,cap_sys_time,cap_mknod,cap_syslog,cap_sys_ptrace,cap_linux_immutable,cap_net_admin,cap_bpf,cap_perfmon,cap_mac_admin,cap_mac_override \
 --shell=/bin/sh -- -c '
 set -eu
 [ "$(id -u)" = 0 ]
 [ "$(awk '"'"'{print $1":"$2":"$3}'"'"' /proc/1/uid_map)" = 0:500000:65536 ]
 /bin/busybox mount -o remount,bind,ro,nosuid,nodev,noexec /proc
 /bin/busybox rm -f /usr/bin/unshare /usr/bin/newuidmap /usr/bin/newgidmap /usr/sbin/capsh /usr/lib64/libcap.so.2 /lib64/libc.so.6 /lib/ld-linux-aarch64.so.1
 /bin/busybox rm -f /system/etc/passwd /system/etc/group /system/etc/subuid /system/etc/subgid
 /bin/busybox rmdir /usr/bin /usr/sbin /usr/lib64 /usr /lib /lib64
 exec /bin/busybox env -i PATH=/bin LC_ALL=C /bin/busybox setpriv --nnp /bin/busybox sh /preflight.sh
'
