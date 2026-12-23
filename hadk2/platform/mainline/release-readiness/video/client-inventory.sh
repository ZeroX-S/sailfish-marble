#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for id in jolla-gallery jolla-mediaplayer jolla-camera jolla-browser;do
 f=/usr/share/applications/$id.desktop;[ -f "$f" ]||continue
 echo "desktop=$id"
 grep -E '^Exec=|^X-Maemo-Service=|^\[X-Sailjail\]|^Permissions=|^ApplicationName=|^OrganizationName=|^X-Nemo-Application-Type' "$f"
done
for f in /etc/profile.d/*gst* /usr/share/booster-session.d/*gst*;do [ ! -e "$f" ]||grep -EH 'GST_[A-Z0-9_]+=' "$f"|head -4;done
for f in /usr/lib64/qt5/plugins/mediaservice/*.so;do
 echo "backend=$f"
 ldd "$f"|awk '$1~/libgst|droidmedia/{print $1}'|xargs
done
for a in /usr/share/jolla-gallery/ /usr/share/jolla-mediaplayer/;do
 [ -d "$a" ] ||continue
 grep -Er '^[[:space:]]*(Video |VideoOutput |MediaPlayer |import QtMultimedia)' "$a" 2>/dev/null |head -8 |cut -b1-117
done
ls /usr/lib64/gstreamer-1.0/libgst*video*so |head -19
ls -l /usr/lib64/marble-iris/gstreamer-1.0 /dev/video0 /dev/video1
for p in /etc/sailjail/permissions/*Media* /etc/sailjail/permissions/*Video* /etc/sailjail/permissions/*Camera*;do
 [ ! -e "$p" ]||{ echo "$p";grep -E 'video|/dev/dri/|/dev/|v4l|include' "$p"|head -14;}
done
