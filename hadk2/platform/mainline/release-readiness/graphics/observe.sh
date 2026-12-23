#!/bin/sh
# One tracefs instance. No changes to global events, no command buffers,
# process names, users' windows, storage, sound, or instrumentation on exit.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
boot=$(cat /proc/sys/kernel/random/boot_id)
bb=/usr/libexec/marble-official/busybox
probe=/usr/libexec/marble-halium-hwc2/egl-probe
kg=/sys/class/kgsl/kgsl-3d0
bl=/sys/class/backlight/ae94000.dsi.0/bl_power
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat "$kg/gpu_model")" = Adreno730v3 ]
[ "$(cat "$bl")" = 4 ] || { echo "skip=display-on";exit 6; }
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
echo "a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  $probe"|sha256sum -c -
for t in /sys/kernel/tracing /sys/kernel/debug/tracing;do [ ! -f "$t/available_events" ] ||break;done
[ -d "$t/instances" ] && [ "$(findmnt -rn -o FSTYPE --target "$t")" = tracefs ] ||exit 7
state(){
 cat /proc/sys/kernel/random/boot_id
 for p in lipstick pulseaudio sensorfwd mce dsme-server; do pidof "$p"||return 1;done
 systemctl show marble-halium-camera.service -p MainPID -p NRestarts
 cat "$t/tracing_on" "$t/current_tracer" "$t/events/kgsl/enable"
}
before=$(state)
w=$(mktemp -d /run/marble-gpu.XXXXXXXX)
name=${w##*/}
inst=$t/instances/$name
echo "boot=$boot|run=$name|display=$(cat "$bl")"
events='kgsl_gen7_irq_status kgsl_context_create kgsl_context_destroy kgsl_issueibcmds adreno_drawctxt_switch adreno_cmdbatch_submitted adreno_cmdbatch_retired kgsl_pwr_set_state'
made=0
cleanup(){
 rc=$?
 trap - EXIT INT HUP TERM
 if [ "$made" = 1 ];then
  echo 0 > "$inst/tracing_on" ||rc=80
  echo 0 > "$inst/events/kgsl/enable" ||rc=81
  rmdir "$inst" ||rc=82
 fi
 cd /
 rm -rf -- "$w"||rc=83
 [ "$before" = "$(state)" ] ||rc=84
 echo "cleanup=$rc|instance_present=$([ -d "$inst" ] && echo yes || echo no)|bl_power=$(cat "$bl")"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' INT HUP TERM
cd "$w"
mkdir "$inst";made=1
echo 0 > "$inst/tracing_on"
echo 768 > "$inst/buffer_size_kb"
echo boot > "$inst/trace_clock"
grep -Fq '[boot]' "$inst/trace_clock"
for e in $events;do echo 1 >"$inst/events/kgsl/$e/enable";done
grep -q 'AHBERROR' "$inst/events/kgsl/kgsl_gen7_irq_status/format"
: > "$inst/trace"
counters(){
 echo "checkpoint=$1|uptime=$(cut -d' ' -f1 /proc/uptime)|state=$(cat "$kg/device/power/runtime_status")|preempt=$(cat "$kg/preempt_count")"
 echo "$1|faults=$(cat "$kg/gpufaults")|pages=$(tail -1 "$kg/pagefaults")"
}
phase(){ printf 'phase=%s\n' "$1" > "$inst/trace_marker"; }
is_idle(){
 [ "$(cat "$bl")" = 4 ] && [ "$before" = "$(state)" ]
}
counters start
is_idle
case "$(sha256sum "$PROBE"|cut -d' ' -f1)" in
 64653e3f9442eda50e2d009b6a88e18ab22def90a03f99c33ef31b89ac7e08ca) trials='mesa vendor';;
 d7e2dc2bee2bd33b3c2fc5fc997ecbd6908dbf0c50c50a2ca3bb7ecd004367d2) trials='reference br';;
 1dbc178acf3ff5c6f47ce95ce0e64d75c292e2c20dd56a0439259543139845af) trials='raw reference';;
 6bc9ce4479aca00fa1deb82fb1aaa33a5ace42a0f1d7fbf67cd7fc5015da03c2) trials='window';;
 af9f23aa270903110e011671a7ea33c5a630d541ea6429b47b0f07452345781e) trials='qt';;
 *) exit 12;;
esac
if [ -n "$trials" ];then
 tar -xf "$PROBE"
 sha256sum -c SHA256SUMS
 mkdir -m755 mesa/dri
 chmod 711 "$w";chmod 755 frames mesa;chmod 755 mesa/lib*
 printf '{"file_format_version":"1.0.1","ICD":{"api_version":"1.4.348","library_arch":"64","library_path":"%s/mesa/libvulkan_freedreno.so"}}\n' "$w" > "$w/turnip.json"
 chmod 644 "$w/turnip.json"
 mkdir -m700 runtime
 chown defaultuser runtime
 [ "$(findmnt -rn -o FSTYPE --target "$w")" = tmpfs ]
 mkdir -m755 path
 ln -s /vendor/lib64/egl/eglSubDriverAndroid.so path/eglSubDriverAndroid.so
 for f in mesa/lib*;do
  if LD_LIBRARY_PATH="$w/mesa" ldd "$f" 2>&1|grep -q 'not found';then echo "missing=$f";LD_LIBRARY_PATH="$w/mesa" ldd "$f"|grep -F 'not found';exit 9;fi
 done
fi
echo 1 > "$inst/tracing_on"
phase idle
sleep 1
for kind in $trials;do
 case "$kind" in
 window|qt)
  if [ "$kind" = qt ];then chmod 755 qt-server qt-window;fi
  chmod 755 wayland-test raw.so
  printf '{"file_format_version":"1.0.1","ICD":{"api_version":"1.4.348","library_arch":"64","library_path":"%s/raw.so"}}\n' "$w" > "$w/turnip.json"
  chmod 644 "$w/turnip.json"
  echo "icd=$kind|sha=$(sha256sum raw.so|cut -d' ' -f1)"
  ;;
 reference|br|raw)
  chmod 755 "$kind.so"
  printf '{"file_format_version":"1.0.1","ICD":{"api_version":"1.4.348","library_arch":"64","library_path":"%s/%s.so"}}\n' "$w" "$kind" > "$w/turnip.json"
  chmod 644 "$w/turnip.json"
  echo "icd=$kind|sha=$(sha256sum "$kind.so"|cut -d' ' -f1)"
  ;;
 esac
 steps='empty warm cold finish'
 if [ "$kind" = window ];then steps='wayland';fi
 if [ "$kind" = qt ];then steps='qml';fi
 # For follow-up tests, use only two reference workloads.
 if [ "$trials" = 'raw reference' ] && [ "$kind" = reference ];then steps='empty warm';fi
 for step in $steps;do
  phase "$kind-$step"
  if [ "$kind" != vendor ];then
   set -- EGL_PLATFORM=surfaceless LD_LIBRARY_PATH="$w/mesa" VK_DRIVER_FILES="$w/turnip.json" VK_ICD_FILENAMES="$w/turnip.json" MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink LIBGL_DRIVERS_PATH="$w/mesa/dri" MESA_SHADER_CACHE_DISABLE=true
  else
   set -- EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null HYBRIS_LD_LIBRARY_PATH="$w/path:/usr/libexec/droid-hybris/system/lib64:/system/lib64:/odm/lib64:/vendor/lib64"
  fi
  log="$kind-$step"
  rc=0
  if [ "$step" = qml ];then
    "$bb" timeout -k 2 17 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME="$w/runtime" XDG_RUNTIME_DIR="$w/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$w/runtime/no-session-bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$w/runtime/no-system-bus" "$@" EGL_PLATFORM=wayland MESA_VK_WSI_DEBUG=sw "$w/qt-server" > "$log.log" 2> "$log.err" ||rc=$?
  elif [ "$step" = wayland ];then
    "$bb" timeout -k 2 17 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME="$w/runtime" XDG_RUNTIME_DIR="$w/runtime" "$@" EGL_PLATFORM=wayland MESA_VK_WSI_DEBUG=sw "$w/wayland-test" > "$log.log" 2> "$log.err" ||rc=$?
  else
   "$bb" timeout -k 1 9 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME="$w/runtime" XDG_RUNTIME_DIR="$w/runtime" "$@" "$w/frames" "$step" > "$log.log" 2> "$log.err" ||rc=$?
  fi
  cat "$log.log"
  cat "$log.err"
  [ "$(cat "$kg/gpufaults"|tr -d ' 0')" = "" ] || exit 21
  echo "test=$log|rc=$rc"
  [ "$rc" = 0 ] || exit 10
  sleep 0.5
  is_idle
  counters "$log"
 done
done
phase done
echo 0 > "$inst/tracing_on"
counters stop
# Keep only timestamps, numeric context and dispatch fields. Round trip
# KGSL status flag strings and no task names, pointers or command contents.
awk '
/^#/ {next}
{
 if (!match($0,/[0-9]+[.][0-9]+: [a-z0-9_]+:/)) next
 row=substr($0,RSTART);split(row,a," ")
 ts=a[1];sub(/:$/,"",ts)
 kind=a[2];sub(/:$/,"",kind)
 if (kind=="tracing_mark_write") {if(a[3]~/^phase=[a-z0-9_-]+$/)print ts,a[3];next}
 if (kind!~/^(kgsl_|adreno_)/)next
 printf "%s %s",ts,kind
 for(i=3;i<=length(a);i++){
   if(a[i]~/^(status|state|ctx|newctx|oldctx|level|ts|rb_id|inflight|ctx_prio|priority|recovery|type|result|numibs)=[a-zA-Z0-9_|+-]+,?$/)printf " %s",a[i]
 }
 print ""
}' "$inst/trace"
awk -F: '/^(overrun|commit overrun|dropped events):/{n+=$2}END{print "trace_loss="n+0;exit(n!=0)}' "$inst"/per_cpu/cpu*/stats
is_idle
echo "trace_done=1|boot=$boot"
