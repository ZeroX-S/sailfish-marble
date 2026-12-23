#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' sailfish-components-gallery-qt5
rpm -V --noscripts sailfish-components-gallery-qt5
f=/usr/lib64/qt5/qml/Sailfish/Gallery/ThumbnailBase.qml
grep -nE 'property |height:|source:|width:|[Gg]rid|^import |^([A-Za-z]+) [{]' "$f" |head -58
sha256sum "$f" /usr/lib64/qt5/qml/Sailfish/Gallery/ThumbnailImage.qml /usr/lib64/qt5/qml/Nemo/Thumbnailer/libnemothumbnailer.so /usr/bin/thumbnaild /usr/share/jolla-gallery/pages/GalleryGridPage.qml
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
