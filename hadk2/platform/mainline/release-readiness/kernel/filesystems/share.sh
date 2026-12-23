#!/bin/busybox sh
# Only inside the in-memory virt guest. There are no routes to other hosts.
set -eu
b(){ /bin/busybox "$@"; }
b mount -t proc proc /proc
b mount -t devtmpfs devtmpfs /dev
b mount -t sysfs sysfs /sys
[ "$$" = 1 ]
[ "$(b tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
b grep -qw marble_share_lab=1 /proc/cmdline
[ ! -b /dev/sda ] && [ ! -b /dev/vda ] && [ ! -e /dev/kgsl-3d0 ] || exit 10
[ "$(b ls /sys/class/net)" = lo ]
[ "$(b uname -r)" = 7.2.8-marble-hadk2 ]
finish(){
 rc=$?
 trap - EXIT
 if [ "$rc" != 0 ];then
   b dmesg|b tail -13
   for log in /run/*.log /var/log/samba/*;do
    [ -f "$log" ] || continue
    echo "diagnostics=$log";b tail -12 "$log"
   done
 fi
 echo "share_rc=$rc"
 b poweroff -f
}
trap finish EXIT
export PATH=/bin:/sbin:/usr/bin:/usr/sbin LC_ALL=C HOME=/tmp
export LD_LIBRARY_PATH=/usr/lib/ganesha:/usr/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu/samba:/lib/aarch64-linux-gnu
b ip addr add 127.0.0.1/8 dev lo || :
b ip link set lo up
[ -z "$(b ip route show default)" ]
echo "scope=$(b uname -r)|interfaces=lo|disks=0"
b mkdir -p /var/lib/nfs /var/lib/ganesha /var/log/samba /var/lib/samba/private /var/cache/samba /var/lib/samba/lock /run/samba /run/ganesha /run/rpcbind /etc/samba /etc/ganesha /srv/share /var/lib/ganesha/v4recov /var/lib/ganesha/v4old
b ln -s /run /var/run
b ln -s /proc/mounts /etc/mtab
b hostname marble-virt
echo '127.0.0.1 localhost marble-virt' > /etc/hosts
b printf 'root:x:0:0:root:/root:/bin/false\nnobody:x:65534:65534:nobody:/nonexistent:/bin/false\n_rpc:x:107:107:rpc:/run/rpcbind:/bin/false\n' >/etc/passwd
b printf 'root:x:0:\nnogroup:x:65534:\n_rpc:x:107:\n' >/etc/group
b printf 'hosts: files\npasswd: files\ngroup: files\n' >/etc/nsswitch.conf
b chmod 1777 /tmp
b chown 65534:65534 /srv/share
b chmod 0700 /srv/share
b cat >/etc/samba/smb.conf <<'CONF'
[global]
    workgroup = LAB
    netbios name = MARBLEVIRT
    server role = standalone server
    interfaces = lo
    bind interfaces only = yes
    disable netbios = yes
    smb ports = 445
    server min protocol = SMB3_00
    load printers = no
    printing = bsd
    printcap name = /dev/null
    disable spoolss = yes
    map to guest = Bad User
    guest account = nobody
    log level = 1
[lab]
    path = /srv/share
    read only = no
    guest only = yes
    guest ok = yes
    hosts allow = 127.0.0.1
CONF
b cat >/etc/ganesha/ganesha.conf <<'CONF'
NFS_CORE_PARAM {
 Protocols = 4;
 Enable_NLM = false;
 Enable_RQUOTA = false;
}
NFSv4 {
 UseGetpwnam = true;
 Only_Numeric_Owners = true;
 Graceless = true;
 Lease_Lifetime = 30;
}
EXPORT {
 Export_ID = 25;
 Path = "/ram";
 Pseudo = "/lab";
 Access_Type = RW;
 Protocols = 4;
 Transports = TCP;
 SecType = sys;
 FSAL {Name = MEM;}
}
MEM { Inode_Size = 1048576; }
CONF
case "$(b cat /phase)" in
 nfs)
   /usr/bin/ganesha.nfsd -F -f /etc/ganesha/ganesha.conf -L /run/nfs.log >/run/ganesha.log 2>&1 &
   server=$!
   src=127.0.0.1:/lab;kind=nfs4
   opts=vers=4.1,proto=tcp,port=2049,addr=127.0.0.1,clientaddr=127.0.0.1,sec=sys,soft,timeo=15,retrans=2;;
 smb)
   while read -r mod;do
    b insmod "/modules/$mod.ko"
    [ -e "/sys/module/$mod" ]
   done </order
   /usr/sbin/smbd --foreground --no-process-group --debug-stdout > /run/samba.log 2>&1 &
   server=$!
   src=//127.0.0.1/lab;kind=cifs
   opts=vers=3.1.1,ip=127.0.0.1,sec=none,cache=none,iocharset=utf8;;
 *)exit 11;;
esac
b sleep 2
kill -0 "$server"
echo "server=$kind|target=$src"
attach(){
 b timeout -k 1 12 /bin/busybox mount -t "$kind" -o "$1,nodev,nosuid,noexec,$opts" "$src" /mnt
 b grep -F " /mnt $kind $1," /proc/mounts
}
attach rw
b mkdir /mnt/work
b cp /probe /mnt/transient
b mv /mnt/transient /mnt/work/item
b sync
b cmp /probe /mnt/work/item
if [ "$kind" = cifs ];then b cmp /probe /srv/share/work/item;echo 'smb_local_compare=pass';fi
b umount /mnt
echo 'upload=pass'
attach ro
value=$(b sha256sum /mnt/work/item)
[ "${value%% *}" = "$(b cat /sha)" ]
b cmp /probe /mnt/work/item
if b touch /mnt/work/denied 2>/reject;then exit 12;fi
b grep -Fiq 'read-only file system' /reject
echo "readback=$kind|sha=${value%% *}|ro=denied"
b umount /mnt
attach rw
b rm /mnt/work/item
b rmdir /mnt/work
b sync
b umount /mnt
attach ro
[ ! -e /mnt/work ] && [ ! -e /mnt/transient ] ||exit 13
b umount /mnt
if b grep -q ' /mnt ' /proc/mounts;then exit 14;fi
echo "cleanup=$kind|deleted=1|mounts=0"
