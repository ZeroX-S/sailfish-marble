# Attribute only new contexts. Never inspect buffer memory, command lines,
# user files or application data. Only report package-owned OS executables.
context_dir=/sys/kernel/debug/kgsl/kgsl-3d0/ctx
baseline(){
 for f in "$context_dir"/[0-9]*;do
  [ -f "$f" ] ||continue
  echo "${f##*/}"
 done
}
role(){
 f=$1
 id=${f##*/}
 case "$id" in *[!0-9]*)return;;esac
 [ -r "$f" ] ||return
 line=$(head -1 "$f" 2>/dev/null) ||return
 pid=$(printf '%s\n' "$line" |sed -n 's/.*process: .* (\([0-9][0-9]*\)) tid: .*/\1/p')
 case "$pid" in ''|*[!0-9]*)return;;esac
 [ -e "/proc/$pid/exe" ] ||return
 exe=$(readlink "/proc/$pid/exe") ||return
 system=unknown
 case "$exe" in
   /usr/bin/*|/usr/libexec/*|/usr/sbin/*)
    pkg=$(rpm -qf --qf '%{NAME}' "$exe" 2>/dev/null ||:)
    case "$pkg" in
     lipstick*|sailfish-*|jolla-*|nemo-*|qt5-*|maliit-*|maliit-framework-wayland|droid-*|adaptation-marble-*|voicecall-*|mapplauncherd*|msync*|libhybris*|mce)
      system=$pkg/"${exe##*/}";;esac;;
   /vendor/bin/hw/android.hardware.graphics*|/system/bin/surfaceflinger)
    system=${exe##*/};;
 esac
 for name in maliit-server voicecall-ui jolla-camera lipstick; do
  if [ "$pid" = "$(pidof "$name" 2>/dev/null||:)" ]; then system="$name";fi
 done
 if [ "$system" = unknown ];then
  case "$exe" in
   /usr/bin/*|/usr/libexec/*)
    if [ "$(rpm -qf --qf '%{VENDOR}' "$exe" 2>/dev/null ||:)" = meego ];then system="os:$pkg";fi;;
   /opt/*)system=private-client;;
  esac
 fi
 same=$(awk -v pid="$pid" '$1=="id:" {gsub(/[()]/,"",$9);if($9==pid && $2<=20)print $2}' "$w/owner-ids" |tr '\n' ',' ||:)
 echo "shared_confirmed=$same"
 type=$(echo "$line" |awk '{print $4}' |tr -cd 'a-z0-9A-Z')
 drivers=$(awk '$2~/x/ {if ($6~/libGLESv2_adreno|libEGL_adreno/)a++;if ($6~/libgallium|libvulkan_freedreno/)b++;if ($6~/libqwayland/)c++;if ($6~/libhwcomposer/)d++;if ($6~/libmarble/)e++;if ($6~/libQt5Quick/)f++}END{print "adreno="a+0"|mesa="b+0"|wl="c+0"|hwc="d+0"|board="e+0"|quick="f+0}' "/proc/$pid/maps" 2>/dev/null) ||return
 echo "owner=$system|ctx=$id|type=$type|lipstick=$([ "$lip" = "$pid" ]&&echo 1||echo 0)|$drivers"
}
diff_ctx(){
 for f in "$context_dir"/[0-9]*;do
  [ -e "$w/seen-${f##*/}" ] && continue
  if grep -qx "${f##*/}" "$w/contexts";then : >"$w/seen-${f##*/}"; continue;fi
  role "$f" ||:
  : >"$w/seen-${f##*/}"
 done
}
baseline >"$w/contexts"
for f in "$context_dir"/[0-9]*;do head -1 "$f";done |awk '$1=="id:"{print $1,$2,"- - - - - -",$9}' >"$w/owner-ids"
role "$context_dir/2"
echo "prior_contexts=$(wc -l < "$w/contexts")"
diff_ctx
