#!/bin/sh
export COPYFILE_DISABLE=1
# Inside a fresh private namespace only. Mount the three existing API 32
# trees as read-only, without running an executable from any donor tree.
set -eu
[ "$$" = 1 ] && [ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(findmnt -nro FSTYPE --mountpoint "$vroot")" = overlay ]
donor=/var/lib/marble-halium/partitions
safe_dir "$donor";safe_dir "$vroot$donor"
for part in system vendor odm;do
 safe_dir "$donor/$part"
 [ "$(findmnt -nr -o FSTYPE --target "$donor/$part")" = ext4 ]
 if [ ! -d "$vroot$donor/$part" ];then mkdir "$vroot$donor/$part";fi
 safe_dir "$vroot$donor/$part"
 mount --bind "$donor/$part" "$vroot$donor/$part"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$vroot$donor/$part"
 flags=$(findmnt -nro OPTIONS --mountpoint "$vroot$donor/$part")
 for f in ro nodev nosuid noexec;do case ",$flags," in *",$f,"*) :;;*)exit 65;;esac;done
done
devices "$vroot"
touch "$vroot/run/marble-hardware"
# This is precisely the installed SFOS mount helper. No slot command, LXC or
# Android init. All commands and bind destinations are inside the scratch root.
hook=/usr/libexec/marble-official/mount-android
echo "d0ac01230ac01d7cd8b265bbba6e8b6b871eb71809cda2c20140af4e5399cfce  $vroot$hook"|"$bb" sha256sum -s -c -
enter(){
 env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C HOME=/root chroot "$vroot" /bin/sh "$hook" "$1"
}
[ ! -e "$vroot/dev/block" ] && [ ! -e "$vroot/run/dbus" ] && [ ! -e "$vroot/run/systemd" ]
enter start
stage=$vroot/run/marble-halium
[ -f "$stage/mounted" ] && [ "$(stat -c %u:%g:%a "$stage")" = 0:0:755 ]
[ "$(stat -c %d:%i "$stage/root")" = "$(stat -c %d:%i "$vroot/android")" ]
[ "$(stat -c %d:%i "$stage/root")" != "$(stat -c %d:%i /run/marble-halium/root)" ]
[ "$(findmnt -nr -o FSTYPE --mountpoint "$stage/root/data")" = tmpfs ]
[ -z "$(ls -A "$stage/root/data")" ]
[ "$(stat -Lc %d:%i "$stage/root/vendor/etc/init/vndservicemanager.rc")" = "$(stat -Lc %d:%i "$vroot/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc")" ]
pkg=$vroot/usr/share/marble-init-policy
(
 cd "$stage/root"
 for part in system/bin system/etc/init system/etc/init/hw system/system_ext/etc/init vendor/etc/init;do
  [ -d "$part" ] && [ "$(readlink -f "$part")" = "$PWD/$part" ] ||exit 66
 done
 set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
 echo "source_count=$#"
 [ "$#" = 217 ]
 for f in "$@";do [ -f "$f" ] && [ ! -L "$f" ] ||exit 67;done
 "$bb" sha256sum -s -c "$pkg/host.sha256" || { sha256sum -c "$pkg/host.sha256" |grep -v ': OK$';exit 68; }
 stat -c '%n|%u:%g:%a:%s' "$@" |sort |cmp - "$pkg/modes"
 tar --exclude='._*' --exclude='.DS_Store' -cf "$w/source.tar" "$@"
 echo 'api32=verified|sources=217|userdata=empty|vndservicemanager=overlaid|android_init=0'
)
# Measure the current, unmodified mount guard on the proposed root.
check_lv=/usr/libexec/marble-official/assert-lv
echo "41c6b8a17c8e4677c6f59fe42d45a9218808f76f96e816afd623503bed669d6d  $vroot$check_lv"|"$bb" sha256sum -s -c -
if limited "$vroot" /bin/sh "$check_lv" / root;then exit 69;fi
if limited "$vroot" /bin/sh "$check_lv" /home home;then exit 69;fi
echo 'original_handoff=refused|root=overlay|home=not-mounted|activation=0'
enter stop
[ ! -e "$stage" ] && [ -z "$(ls -A "$vroot/android")" ]
for part in proc sys run dev;do umount -R "$vroot/$part";done
for part in vendor system odm;do umount "$vroot$donor/$part";done
echo 'android_cleanup=complete|android_services_started=0|real_home=0'
