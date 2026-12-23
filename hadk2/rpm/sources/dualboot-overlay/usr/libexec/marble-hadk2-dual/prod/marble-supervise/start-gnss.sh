#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
umask 077
payload=/usr/libexec/marble-official/gnss
bb=/usr/libexec/marble-official/busybox
root= guest= stage= location_pid= gnss_pid= location_job= gnss_job= created_mountpoints=
android() { "$bb" timeout -k 2 5 lxc-attach -n android --clear-env -- "$@" </dev/null; }
cleanup() {
 rc=$?
 trap - EXIT HUP INT TERM
 for p in "$gnss_pid" "$location_pid" "$gnss_job" "$location_job"; do [ -z "$p" ] || kill "$p" 2>/dev/null || :; done
 for n in $(seq 1 80); do
  live=0
  for p in "$gnss_pid" "$location_pid" "$gnss_job" "$location_job"; do [ -z "$p" ] || ! kill -0 "$p" 2>/dev/null || live=1; done
  [ "$live" = 0 ] && break
  sleep 0.1
 done
 for p in "$gnss_pid" "$location_pid" "$gnss_job" "$location_job"; do
  [ -z "$p" ] || { kill -KILL "$p" 2>/dev/null || :; wait "$p" 2>/dev/null || :; }
 done
 if [ -n "$stage" ] && [ -d "$stage" ] && [ ! -L "$stage" ]; then
  case "$stage" in "$root"/dev/.marble-official-gnss.????????) rm -r -- "$stage";; *) rc=1;; esac
 fi
 for path in $created_mountpoints; do rmdir -- "$root/$path" || rc=1; done
 printf 'marble_official_gnss_cleanup=complete|private-state=removed|exit=%s\n' "$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM
[ "$(uname -r)" = 7.2.8-marble-hadk2 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
systemctl is-active --quiet droid-hal-init.service
systemctl is-active --quiet marble-halium-modem.service
for n in $(seq 1 20); do
 guest=$(lxc-info -n android -pH 2>/dev/null || :)
 case "$guest" in ''|*[!0-9]*) ;; *)
 root=/proc/$guest/root
 [ ! -x "$root/vendor/bin/hw/android.hardware.gnss-aidl-service-qti" ] || break
 ;; esac
 sleep 1
done
[ -n "$root" ] && [ -x "$root/vendor/bin/hw/android.hardware.gnss-aidl-service-qti" ]
[ -x "$root/vendor/bin/loc_launcher" ]
[ "$(readlink /proc/1/ns/user)" = "$(readlink /proc/$guest/ns/user)" ]
[ "$(readlink /proc/1/ns/net)" != "$(readlink /proc/$guest/ns/net)" ]
awk '$5=="/data" && / - tmpfs / {ok=1} END {exit !ok}' /proc/$guest/mountinfo
[ -z "$(pidof android.hardware.gnss-aidl-service-qti || :)" ]
[ -z "$(pidof loc_launcher || :)" ]
for service in gnss_service loc_launcher; do
 case "$(android /system/bin/getprop init.svc.$service)" in ''|stopped) ;; *) printf 'marble_official_gnss=blocked|reason=foreign-android-service\n'; exit 1;; esac
done
for path in dev/socket/location data/vendor/location; do
 [ ! -L "$root/$path" ]
 if [ ! -d "$root/$path" ]; then
  mkdir -m 0755 -- "$root/$path"
  created_mountpoints="$created_mountpoints $path"
 fi
done
stage=$(mktemp -d "$root/dev/.marble-official-gnss.XXXXXXXX")
chmod 0755 "$stage"
for path in socket socket/mq socket/xtra socket/ehub socket/dgnss data data/mq data/xtwifi; do
 install -d -m 0770 -o 1021 -g 1021 "$stage/$path"
done
install -m 0755 "$payload/run-gnss-with-qrtr" "$stage/launch"
guest_stage=${stage#"$root"}
nsenter --target "$guest" --mount --pid --root --wd -- "$guest_stage/launch" "$guest_stage" location &
location_job=$!
for n in $(seq 1 30); do
 kill -0 "$location_job"
 for p in $(pidof loc_launcher || :); do
  if cmp -s /proc/$$/cgroup /proc/$p/cgroup; then location_pid=$p; break; fi
 done
 [ -z "$location_pid" ] || break
 sleep 0.1
done
[ -n "$location_pid" ]
[ "$(awk '/^Uid:/ {print $2}' /proc/$location_pid/status)" = 1021 ]
nsenter --target "$guest" --mount --pid --root --wd -- "$guest_stage/launch" "$guest_stage" &
gnss_job=$!
endpoint='android.hardware.gnss@2.1::IGnss/default'
ready=0
for n in $(seq 1 12); do
 kill -0 "$gnss_job" && kill -0 "$location_pid"
 for p in $(pidof android.hardware.gnss-aidl-service-qti || :); do
  if cmp -s /proc/$$/cgroup /proc/$p/cgroup; then gnss_pid=$p; break; fi
 done
 if [ -n "$gnss_pid" ] && android /system/bin/lshal -i --types=b 2>/dev/null | grep -Fxq "$endpoint"; then ready=1; break; fi
 sleep 1
done
[ "$ready" = 1 ]
[ "$(readlink /proc/$gnss_pid/ns/net)" = "$(readlink /proc/1/ns/net)" ]
[ "$(awk '/^Uid:/ {print $2}' /proc/$gnss_pid/status)" = 1021 ]
[ "$(awk '/^NoNewPrivs:/ {print $2}' /proc/$gnss_pid/status)" = 1 ]
[ "$(awk '/^Seccomp:/ {print $2}' /proc/$gnss_pid/status)" = 2 ]
printf 'marble_official_gnss=ready|backend=hidl-2.1|uid=1021|host-qrtr=yes|seccomp=local-hardware-only|state=volatile-private|gnss_pid=%s|location_pid=%s\n' "$gnss_pid" "$location_pid"
systemd-notify --ready --status='GNSS HIDL 2.1 registered; acquisition remains controlled by GeoClue'
# Begin Marble passive supervision
if [ -x /usr/libexec/marble-supervise/watcher ]; then
    /usr/libexec/marble-supervise/watcher --parent "$$" --pid "$gnss_pid" --pid "$location_pid" </dev/null &
    marble_monitor_pid=$!
    wait "$marble_monitor_pid" || :
    unset marble_monitor_pid
fi
# End Marble passive supervision
while kill -0 "$gnss_pid" && kill -0 "$location_pid"; do sleep 2; done
printf 'marble_official_gnss=failed|reason=child-exited\n'
exit 1
