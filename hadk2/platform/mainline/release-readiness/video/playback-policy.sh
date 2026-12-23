#!/bin/sh
# Inspect declared media app rules and libexec packaging only. No app launch.
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
rpm -q jolla-gallery jolla-mediaplayer sailjail gstreamer1.0-plugins-good qt5-qtmultimedia ||:
for d in /usr/share/applications/jolla-gallery.desktop /usr/share/applications/jolla-mediaplayer.desktop; do
 rpm -qf "$d"
 grep -E '^Exec=|^DBus|^Permissions=|^ApplicationName=|^[A-Za-z-]*Service|^MimeType=' "$d"|cut -c1-192
done
for key in Base Audio MediaIndexing Videos MarbleCameraAac;do f=/etc/sailjail/permissions/$key.permission
 [ ! -f "$f" ]||{ echo "file=$f";grep -E '^(include |env |private-dev|private-lib|whitelist |blacklist |noblacklist |read-only |bind )' "$f"|grep -iE 'gst|video|audio|/dev/|jail|private-dev|media' |head -25; }
done
ls /etc/sailjail |head -23
for name in /usr/share/dbus-1/services/com.jolla.gallery.service /usr/share/dbus-1/services/com.jolla.mediaplayer.service /etc/sailjail/permissions/MarbleCameraAac.permission;do
 [ ! -f "$name" ]||cat "$name"
done
ls -d /usr/lib64/gstreamer-1.0 /usr/lib64/gstreamer-1.0/*/ /usr/lib64/gstreamer* 2>/dev/null|head -8 || :
rpm -qf /usr/lib64/qt5/plugins/mediaservice/libgstmediaplayer.so
