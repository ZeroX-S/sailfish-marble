#!/bin/sh
# Installed Qt APIs, no queries to live databases.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
packages='qt5-qtdocgallery qt5-qtdeclarative qt5-qtgui qt5-qtdeclarative-qtquick libqt5sparql'
rpm -q --qf 'installed=%{NEVRA}|%{SHA1HEADER}\n' $packages
rpm -V --noscripts $packages
echo 'verified=qt'
ls /usr/lib64/qt5/plugins/platforms
for t in /usr/lib64/qt5/qml/QtDocGallery/plugins.qmltypes;do
 grep -En 'DocumentGalleryModel|DocumentGallery|Method |status|Active|Finished|Idle|GalleryStarts|ListModel|itemsChanged' "$t" |head -48
done
awk 'NR>=24 && NR<=69' /usr/share/jolla-gallery/gallery.qml
sha256sum /usr/lib64/libQt5Qml.so.5 /usr/lib64/libQt5DocGallery.so.5 /usr/lib64/qt5/qml/QtDocGallery/libdocgalleryplugin.so /usr/lib64/qt5/plugins/sparqldrivers/libqsparqltrackerdirect.so
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
