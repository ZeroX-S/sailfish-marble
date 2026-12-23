#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -ql nemo-qml-plugin-thumbnailer-qt5 thumbnaild sailfish-components-gallery-qt5 |grep -E '/(qml|bin|dbus-1/interfaces)/'|grep -i -E 'thumb|Media|qmldir|qmltypes'|head -70
sed -n '112,133p' /usr/share/jolla-gallery/pages/GalleryGridPage.qml
for f in $(rpm -ql sailfish-components-gallery-qt5 nemo-qml-plugin-thumbnailer-qt5 |grep -Ei '/(ThumbnailImage[.]qml|.*thumbnail.*/(plugins[.]qmltypes|qmldir))$');do
 echo "qml=$f"
 sed -n '1,102p' "$f" |head -85
done
grep '<node' /usr/share/dbus-1/interfaces/org.nemomobile.Thumbnailer.xml
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
