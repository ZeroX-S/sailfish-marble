#!/bin/sh
# Complete and verify graphics preparation at the Android start boundary.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
prepare=/usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh
stage=/run/marble-hwc2-prepare
config=/usr/share/marble-halium/android.conf
boot=$(cat /proc/sys/kernel/random/boot_id)
fail() { printf 'marble_graphics_barrier=blocked|reason=%s\n' "$1" >&2;exit 1; }
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-hardware ] || fail hardware-context
/usr/libexec/marble-official/assert-lv / root || fail root-lv
printf '%s  %s\n' 479def43865ac1788404c7f76720f4644182c6f5dc86b70b9a7067845e8b58eb "$prepare" |
 "$bb" sha256sum -s -c - || fail preparation-source
prepared()
{
 [ -f "$stage/config-bound" ] && [ ! -L "$stage/config-bound" ] &&
 [ -f "$stage/boot-id" ] && [ ! -L "$stage/boot-id" ] &&
 [ "$(cat "$stage/boot-id")" = "$boot" ] &&
 [ -f "$stage/android.conf" ] && [ ! -L "$stage/android.conf" ] &&
 [ "$(stat -c '%d:%i' "$config")" = "$(stat -c '%d:%i' "$stage/android.conf")" ]
}
case "${1:-}" in
 verify)
  prepared || fail missing-or-stale-preparation
  printf 'marble_graphics_barrier=ready|mode=verify|boot_id=%s\n' "$boot"
  ;;
 start)
  [ "$("$bb" timeout -k 1 4 lxc-info -n android -sH)" = STOPPED ] || fail container-already-running
  source=existing
  if ! prepared; then
   [ ! -e "$stage" ] && [ ! -L "$stage" ] || fail occupied-or-invalid-preparation
   source=start-pre
   "$bb" timeout -k 2 150 "$prepare" start || fail preparation-failed
   prepared || fail preparation-not-published
  fi
  printf 'marble_graphics_barrier=ready|mode=start|source=%s|boot_id=%s\n' "$source" "$boot"
  ;;
 stop)
  [ -d "$stage" ] || exit 0
  [ -f "$stage/boot-id" ] && [ "$(cat "$stage/boot-id")" = "$boot" ] || fail unowned-stop
  [ "$("$bb" timeout -k 1 4 lxc-info -n android -sH)" = STOPPED ] || fail container-still-running
  "$prepare" stop || fail preparation-release
  ;;
 *) exit 2 ;;
esac
