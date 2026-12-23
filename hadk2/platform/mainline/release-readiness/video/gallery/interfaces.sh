#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq ID=sailfishos /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for f in /usr/lib/systemd/user/localsearch-3.service /usr/lib/systemd/user/localsearch-control-3.service /usr/lib/systemd/user/dbus-org.nemomobile.thumbnaild.service;do
 echo "unit=$f"
 grep -E '^(Type|Exec|Environment|BusName|Condition|Limit)' "$f"
done
for f in /usr/share/glib-2.0/schemas/org.freedesktop.Tracker3.*gschema.xml;do
 echo "schema=$f"
 grep -E '<(key |schema |default>)' "$f"|cut -c1-150
done
for f in /usr/share/jolla-gallery/pages/GalleryStartPage.qml /usr/share/jolla-gallery/pages/PhotoIcon.qml /usr/share/jolla-gallery/pages/GalleryGridPage.qml /usr/share/jolla-gallery/pages/ScreenshotsPage.qml /usr/share/jolla-gallery/gallery.qml;do
 [ -f "$f" ] ||continue
 echo "component=$f"
 grep -nEi '(^import|[Mm]odel|[Tt]rack|[Gg]allery|[Dd]ataSource|[Ss]parql|[Gg]rilo|[Dd]ocument|Thumbnail)' "$f" |head -45
done
cat /usr/share/dbus-1/interfaces/org.nemomobile.Thumbnailer.xml |grep -E '(<interface|<method|<signal|<arg )' |head -52
rpm -ql localsearch|grep -E 'lib64|\\.rule|\\.gschema.override' |grep -Ei 'png|jpeg|gstream|pixbuf|\\.override|\\.so$'|head -45
sha256sum /usr/bin/tinysparql /usr/bin/thumbnaild /usr/bin/jolla-gallery /usr/bin/localsearch /usr/bin/gdbus /usr/bin/gsettings /usr/libexec/dconf-service /usr/libexec/localsearch-3 /usr/libexec/localsearch-control-3 /usr/libexec/localsearch-extractor-3 /usr/share/jolla-gallery/gallery.qml /usr/share/jolla-gallery/pages/GalleryStartPage.qml /usr/share/jolla-gallery/pages/PhotoIcon.qml /usr/share/glib-2.0/schemas/gschemas.compiled
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
