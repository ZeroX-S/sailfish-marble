# Included by the video test after a private registry and a small set of
# unmodified SFOS plugins have been prepared. No desktop application is started.
set -eu
mkdir -m755 trial
if [ -f libgstvideo4linux2.so ];then
 cp libgstvideo4linux2.so trial/
 chmod 755 trial/libgstvideo4linux2.so
 codec=$w/trial
else
 codec=/usr/lib64/marble-iris/gstreamer-1.0
 rpm -V --noscripts adaptation-marble-gst-iris
fi
ln -snf /usr/lib64/gstreamer-1.0/libgstvideo4linux2.so plugins/libgstvideo4linux2.so
echo "isolated_path=$codec"
sha256sum "$codec/libgstvideo4linux2.so" plugins/libgstvideo4linux2.so
echo 'env GST_PLUGIN_PATH_1_0='"$codec" >test.profile
chmod 644 test.profile
cat >cache-check <<'INNER'
set -eu
mount --make-rprivate /
for dev in /dev/video*;do
 case "$dev" in /dev/video0|/dev/video1) continue;;esac
 [ -c "$dev" ]||exit 6
 mount --bind /dev/null "$dev"
done
irq(){ awk '/[ ]iris$/ {s=0;for(i=2;i<=9;i++)s+=$i;print s}' /proc/interrupts; }
# Start with the standard plugin, then load exactly the Gallery profile,
# then check that a new unrelated process selects its own plugin again.
test_player(){
 profile=$1
 name=$2
 printf 'profile=%s|program=%s\n' "$profile" "$name"
 case "$name" in mux|scan) program=gst-check;;qt) program=qt-player;;*)exit 5;;esac
 i=$(irq)
 if [ "$profile" = scoped ];then
   profile_file=$PWD/test.profile
   if [ -f use-installed ];then
    profile_file=/etc/sailjail/permissions/jolla-gallery.profile
    [ "$(grep -v '^#' "$profile_file")" = "$(cat test.profile)" ]
    echo "application_profile=$profile_file"
   fi
   set -- /usr/bin/firejail --quiet --profile="$profile_file"
 else
   set --
 fi
 /usr/libexec/marble-official/busybox timeout -k 2 14 runuser -u defaultuser -- env -i \
  MARBLE_HD=1 HOME="$PWD/cache" PATH=/usr/bin:/bin LC_ALL=C XDG_CACHE_HOME="$PWD/cache" \
  GST_REGISTRY="$PWD/cache/registry.bin" GST_REGISTRY_FORK=no GST_DEBUG_NO_COLOR=1 GST_DEBUG=1 \
  GST_PLUGIN_SYSTEM_PATH_1_0="$PWD/plugins" PULSE_SERVER=unix:/run/marble-no-audio \
  "$@" "$PWD/$program" "$name" </dev/null
 j=$(irq)
 echo "attribution=$profile|mode=$name|irqs=$((j-i))"
}
test_player stock mux
test_player stock qt
test_player scoped qt
test_player stock qt
test_player scoped qt
INNER
"$bb" timeout -k 1 54 unshare -m /bin/sh "$w/cache-check"
