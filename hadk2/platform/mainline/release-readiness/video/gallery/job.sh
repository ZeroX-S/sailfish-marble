#!/bin/sh
set -eu
umask 077
[ "$(id -u)" = 100000 ] && [ "$HOME" = /home/index-test ] && [ "$XDG_RUNTIME_DIR" = /run/offline ]
[ -z "$(ls -A "$HOME")" ] && [ -z "$(ls -A /sys)" ] && [ -z "$(ls -A /run/offline)" ]
[ -z "$(ls -A /dev/shm)" ] && [ "$(ls -A /dev|sort|tr '\n' ' ')" = 'null random shm urandom zero ' ]
[ ! -e /run/display ] && [ ! -e /run/user ] && [ ! -e /run/dbus ] && [ ! -e /run/pulse ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/self/status
export XDG_DATA_HOME=$HOME/.local/share XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export XDG_DATA_DIRS=/usr/share XDG_CONFIG_DIRS=/etc/xdg GSETTINGS_BACKEND=keyfile
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/offline/bus DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/no-system-bus
export DCONF_PROFILE=/etc/isolated-profile
export PULSE_SERVER=unix:/run/absent-pulse QT_QPA_PLATFORM=minimal LANG=C QSG_RENDER_LOOP=basic QT_IM_MODULE=compose QT_PLUGIN_PATH=/usr/lib64/qt5/plugins
cd "$HOME"
mkdir -p .config .cache .local/share Pictures/Screenshots Music Videos hidden Documents Downloads Desktop
cat >.config/user-dirs.dirs <<'DIRS'
XDG_PICTURES_DIR="$HOME/Pictures"
XDG_DOCUMENTS_DIR="$HOME/Documents"
XDG_DOWNLOAD_DIR="$HOME/Downloads"
XDG_DESKTOP_DIR="$HOME/Desktop"
XDG_MUSIC_DIR="$HOME/Music"
XDG_VIDEOS_DIR="$HOME/Videos"
DIRS
dbus-daemon --config-file=/run/index.conf --fork --nopidfile
[ -S /run/offline/bus ]
echo "job_uid=$(id -u)|home=$HOME|session=disposable"
gsettings list-recursively org.freedesktop.Tracker3.Miner.Files | grep -E 'index-recursive-directories|index-single-directories|crawling|initial-sleep|enable-monitors|ignored-directories-with-content'
mkdir -p android_storage/Pictures Pictures/Exclude
touch Pictures/Exclude/.nomedia
cp /fixtures/a.png Pictures/marble-a.png
cp /fixtures/b.png Pictures/Screenshots/marble-b.png
cp /fixtures/c.png Pictures/Exclude/marble-c.png
sha256sum Pictures/*.png Pictures/*/*.png
export GIO_USE_VFS=local
/usr/libexec/localsearch-3 --initial-sleep=0 >.cache/service.log 2>&1 &
indexer=$!
trap 'if [ -s .cache/service.log ];then tail -c 1350 .cache/service.log;fi' EXIT
sleep 2
kill -0 "$indexer"
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.ListNames
query() {
 tinysparql query -b org.freedesktop.LocalSearch3 -q 'SELECT ?url ?w ?h WHERE { ?image a nfo:Image ; nie:isStoredAs ?file ; nfo:width ?w ; nfo:height ?h . ?file nie:url ?url } ORDER BY ?url'
}
query
sha256sum -c - <<'FILES'
d78f198dd1377c33df3d24728e06ff9239da391707f480126060caf5cc0f6dab  /usr/share/jolla-gallery/gallery.qml
2db902443a89201e02614539f5e8c6cbda583524faa81587f423401605e919b7  /usr/lib64/qt5/qml/QtDocGallery/libdocgalleryplugin.so
031461aaa37db47e1695580f923644003cb5420911b489dc3caed6846e090c00  /usr/lib64/qt5/plugins/sparqldrivers/libqsparqltrackerdirect.so
FILES
sed -n '24,67p' /usr/share/jolla-gallery/gallery.qml > models.inc
sed '/^ *\/\/ MODELS/r models.inc' /fixtures/models.qml > GalleryTrial.qml
sha256sum models.inc GalleryTrial.qml
ulimit -c 0
export QT_LOGGING_TO_CONSOLE=1 QT_FORCE_STDERR_LOGGING=1
sha256sum -c - <<'PINS'
ba19dbd021bd92ac5a01e9fe3665dac2af68888e30a8492cc4af58e97a063a66  /usr/lib64/qt5/qml/Sailfish/Gallery/ThumbnailBase.qml
a6e95717b2121100110e5d4066415aec7def5e52f16c2614187e21631209b068  /usr/lib64/qt5/qml/Sailfish/Gallery/ThumbnailImage.qml
550cd2f093f2c8588347f8398b26b00d7a5046bb313d7c1ed1b9b73f0e78828f  /usr/lib64/qt5/qml/Nemo/Thumbnailer/libnemothumbnailer.so
2a1fd89359b0cb01679e49918e36f0154935c5a2051f5104ec67e49dfba3db82  /usr/bin/thumbnaild
PINS
variant=$(cat /fixtures/variant)
echo "variant=$variant"
if [ "$variant" = candidate ];then
 library=/run/gallery-library/libnemothumbnailer-qt5.so.1
 LD_LIBRARY_PATH=/run/gallery-library /usr/bin/thumbnaild > thumb.log 2>&1 &
else
 [ "$variant" = stock ] && [ ! -e /run/gallery-library ]
 library=/usr/lib64/libnemothumbnailer-qt5.so.1.0.12
 /usr/bin/thumbnaild > thumb.log 2>&1 &
fi
thumbpid=$!
sleep .45
check_lib(){
 [ "$(readlink /proc/$thumbpid/exe)" = /usr/bin/thumbnaild ] && [ "$(stat -c %u /proc/$thumbpid)" = 100000 ]
 mapped=$(awk '$2~/x/ && $6~/libnemothumbnailer-qt5[.]so/ {print $6}' "/proc/$thumbpid/maps")
 [ "$mapped" = "$library" ] || { echo "unexpected=$mapped";exit 68; }
 echo "library=$mapped|pid=$thumbpid|start=$(awk '{print $22}' /proc/$thumbpid/stat)|sha256=$(sha256sum "$mapped"|cut -d' ' -f1)"
}
check_lib
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner org.nemomobile.Thumbnailer
/run/qmlscene ./GalleryTrial.qml > trial.log 2>&1 &
qml=$!
trap 'tail -c 700 thumb.log;find .cache -type f |grep -v -E "(service.log|tracker3)" |head -17;echo "model_log_begin";cat trial.log;echo "model_log_end"; if [ -s .cache/service.log ];then tail -c 1350 .cache/service.log;fi' EXIT
sleep 0.5
check_session(){
 echo "phase=$1|model=$qml|start=$(awk '{print $22}' /proc/$qml/stat)|index=$indexer|index_start=$(awk '{print $22}' /proc/$indexer/stat)"
 [ "$(readlink /proc/$qml/exe)" = /run/qmlscene ]
 [ "$(readlink /proc/$indexer/exe)" = /usr/libexec/localsearch-3 ]
}
mark(){
 check_session "$1"
 query
}
seen(){
 i=0
 until [ "$(grep -Fc "$1" trial.log || :)" -ge "${2:-1}" ];do
   i=$((i+1))
   if [ "$i" -gt 33 ];then echo "not_seen=$1";query;exit 55;fi
   kill -0 "$indexer"
   sleep 0.2
 done
}
awk '$2~/x/ && $6~/[Gg]allery|[Tt]humbnail|tinysparql|qmlscene|libqminimal|silica/ {print "map=" $6}' /proc/"$qml"/maps |head -22
seen '|photos=Pictures/marble-a.png:320x192|screenshots=Pictures/Screenshots/marble-b.png:192x320|android=|videos=0'
mark base
echo "thumb_session=$(readlink /proc/$thumbpid/exe)"
find .cache -type f|grep -v tracker3|head -15
gdbus introspect --session -d org.nemomobile.Thumbnailer -o / --recurse |grep -E 'node |interface org.nemo|Fetch|Ready|Failed'
gdbus monitor --session --dest org.nemomobile.Thumbnailer > monitor.log &
mon=$!
sleep .3
image=$HOME/Pictures/marble-a.png
cache=$HOME/.cache/org.nemomobile/thumbnails/9f/9f438b210fbab5329407c6bb2467d59113217637-128
fetch(){
 seq=$1
 mode=$2
 source=$(sha256sum "$image"|cut -d' ' -f1)
 echo "request=$seq|source=$source|modified=$(stat -c %Y "$image")|test=$mode"
 ret=$(gdbus call --session --timeout 2 -d org.nemomobile.Thumbnailer -o / -m org.nemomobile.Thumbnailer.Fetch "['file://$image']" 128 false true)
 echo "reply=$ret"
 [ "$ret" = "(uint32 $seq,)" ]
 n=0
 while ! grep -Fq "Thumbnailer.Finished (uint32 $seq,)" monitor.log;do
    n=$((n+1));[ "$n" -le 24 ] ||exit 62
    sleep .1
 done
 grep -F "uint32 $seq," monitor.log
 grep -Fq "Thumbnailer.Ready (uint32 $seq, {'file://$image': '$cache'})" monitor.log
 [ -f "$cache" ] && [ ! -L "$cache" ] && [ "$(stat -c %u "$cache")" = 100000 ]
 [ "$(stat -c %s "$cache")" -lt 24000 ]
 echo "output=$seq|bytes=$(stat -c %s "$cache")|mtime=$(stat -c %Y "$cache")|checksum=$(sha256sum "$cache"|cut -d' ' -f1)"
 echo "sample_begin=$seq"
 base64 "$cache"
 echo "sample_end=$seq"
}
fetch 1 cold
fetch 2 repeat
sleep 1.2
echo 'action=replace'
cp /fixtures/b.png Pictures/.update
mv Pictures/.update "$image"
seen '|photos=Pictures/marble-a.png:192x320|screenshots=Pictures/Screenshots/marble-b.png:192x320|android=|videos=0'
mark replaced
fetch 3 replaced
sleep 1.2
echo 'action=restore'
cp /fixtures/a.png Pictures/.update
mv Pictures/.update "$image"
seen '|photos=Pictures/marble-a.png:320x192|screenshots=Pictures/Screenshots/marble-b.png:192x320|android=|videos=0' 2
mark restored
fetch 4 restored
echo 'action=import' 
cp /fixtures/c.png Pictures/marble-c.png
seen '|photos=Pictures/marble-a.png:320x192,Pictures/marble-c.png:96x72|screenshots=Pictures/Screenshots/marble-b.png:192x320|android=|videos=0'
mark imported
echo 'action=move'
mv Pictures/Screenshots/marble-b.png android_storage/Pictures/marble-b.png
seen '|photos=Pictures/marble-a.png:320x192,Pictures/marble-c.png:96x72|screenshots=|android=android_storage/Pictures/marble-b.png:192x320|videos=0'
mark moved
echo 'action=rename'
mv Pictures/marble-c.png Pictures/renamed.png
seen '|photos=Pictures/marble-a.png:320x192,Pictures/renamed.png:96x72|screenshots=|android=android_storage/Pictures/marble-b.png:192x320|videos=0'
mark renamed
echo 'action=exclude'
mv Pictures/marble-a.png Pictures/Exclude/hidden-a.png
seen '|photos=Pictures/renamed.png:96x72|screenshots=|android=android_storage/Pictures/marble-b.png:192x320|videos=0'
mark excluded
echo 'action=delete'
rm Pictures/renamed.png android_storage/Pictures/marble-b.png
seen '|photos=|screenshots=|android=|videos=0'
wait "$qml"
query
if [ -e "$cache" ];then
 echo "post_remove_cache=present|sha256=$(sha256sum "$cache"|cut -d' ' -f1)"
else
 echo 'post_remove_cache=absent'
fi
[ ! -e "$image" ]
echo "orphan_probe=missing|present_in_exclude=$(test -f Pictures/Exclude/hidden-a.png && echo yes)"
result=$(gdbus call --session --timeout 2 -d org.nemomobile.Thumbnailer -o / -m org.nemomobile.Thumbnailer.Fetch "['file://$image']" 128 false true)
echo "reply=$result"
[ "$result" = "(uint32 5,)" ]
n=0
while ! grep -Fq 'Thumbnailer.Finished (uint32 5,)' monitor.log;do
 n=$((n+1));[ "$n" -le 24 ] ||exit 63
 sleep .1
done
grep -F "uint32 5," monitor.log
if [ -e "$cache" ];then
 echo "after_missing_request=present|sha256=$(sha256sum "$cache"|cut -d' ' -f1)"
else
 echo 'after_missing_request=absent'
fi
check_lib
echo 'model_exit=0'
