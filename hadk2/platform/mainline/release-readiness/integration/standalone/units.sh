#!/bin/sh
# Common read-only probe. Only OS unit names and symlink destinations.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
for target in graphical multi-user sysinit basic local-fs sockets;do
 for file in /etc/systemd/system/"$target.target.wants/"* /usr/lib/systemd/system/"$target.target.wants/"*;do
   [ -L "$file" ] || continue
   case "${file##*/}" in
    marble-*|*droid*|*hybris*|*halium*|*camera*|*sailfish*|*user-session*|*home*|*lipstick*|*quota*|*devicelock*|*ssu*|*zram*|*btrfs*|*lvm*|dbus.*|dbus-*|blue*|sensor*|connman*|ofono*|mce.*|dsme.*|ngfd*|usb-*|sshd.*|*timed*|oneshot*|haptics*|display.*|nfcd.*|systemd-udev*)
      echo "active_link=$file|$(readlink "$file")";;
   esac
 done
done
for path in /etc/systemd/system/*;do
 [ -L "$path" ] && [ "$(readlink "$path")" = /dev/null ] || continue
 case "${path##*/}" in
  marble-*|*droid*|*sensor*|*quota*|*bt*|*alsa*|*audio*|*radio*|*hardware*|*connman*|*rfkill*|*kernel*|*watchdog*|*user-session*|*ofono*) echo "mask=${path##*/}";;
 esac
done
for name in marble-boot-feedback marble-boot-history marble-halium-hwc2-session marble-halium-camera marble-halium-battery marble-halium-vibrator marble-halium-physical-radio@wlan marble-halium-physical-radio@typec marble-halium-modem marble-halium-torch marble-ir marble-dt2w marble-hal-mounts marble-fp-hal marble-halium-wlan-station marble-halium-gnss marble-official-gnss marble-official-ims ofono connman usb-moded sensorfwd droid-hal-init mce dsme display start-user-session;do
 echo "enabled=$name|$(systemctl --root=/ is-enabled "$name.service" 2>/dev/null || :)"
done
for path in /etc/default/marble-hal-mounts /etc/systemd/system/marble-ir.service.d/90-quarantine.conf /usr/libexec/marble-official/assert-lv /usr/share/ssu/board-mappings.d/10-marble.ini;do
 [ ! -f "$path" ]||sha256sum "$path"
done
