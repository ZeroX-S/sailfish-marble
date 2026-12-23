#!/bin/sh
# Sourced in the per-run working directory of observe.sh only. Separate
# tmpfs root and a private read-only view of /usr/libexec for each client.
prepare_package(){
 root=$w/test-root
 pkg=adaptation-marble-private-turnip
 path=/usr/libexec/marble-turnip
 rpm_file=$w/$pkg-26.1.0-1.aarch64.rpm
 [ "$PWD" = "$w" ] && [ ! -e "$path" ] && [ ! -L "$path" ] ||exit 21
 if rpm -q "$pkg" >/dev/null;then exit 22;fi
 [ "$(df -Pk /run|awk 'END{print $4}')" -gt 750000 ]
 [ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2500000 ]
 tar -xf "$PROBE"
 sha256sum -c SHA256SUMS
 echo "0a2e9bdffd86fd28fe5d84920ba86543da904230765d7b483b0632fa3eebb067  $rpm_file"|sha256sum -c -
 rpm -K --nosignature "$rpm_file"
 [ "$(rpm -qp --qf '%{NEVRA}' "$rpm_file")" = "$pkg-26.1.0-1.aarch64" ]
 [ "$(rpm -qpl "$rpm_file"|wc -l)" -eq 18 ]
 if rpm -qpl "$rpm_file"|grep -vE '^/usr/libexec/marble-turnip(/|$)';then exit 23;fi
 if rpm -qp --provides "$rpm_file"|grep -v "^$pkg";then exit 24;fi
 [ -z "$(rpm -qp --scripts "$rpm_file")" ] && [ -z "$(rpm -qp --triggers "$rpm_file")" ] ||exit 25
 mkdir -p "$root/var/lib/rpm" "$w/lower" "$w/runtime"
 chmod 711 "$w";chmod 700 runtime;chown defaultuser runtime
 chmod 755 frames qt-window qt-server wayland-test
 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > "$w/initial"
 rpm -i --test "$rpm_file"
 rpmdb --exportdb > "$w/rpm-headers"
 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < "$w/rpm-headers"
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > "$w/restored"
 cmp "$w/initial" "$w/restored"
 db -i --test "$rpm_file"
 db -i "$rpm_file"
 db -V --noscripts "$pkg"
 (cd "$root$path";"$bb" sha256sum -s -c SHA256SUMS)
 [ "$(sha256sum "$root$path/lib/libvulkan_freedreno.so"|cut -d' ' -f1)" = 5a8aa22d000bc095e6ae64e7f4c179351e9bc5f309350d743fab5bed0ffd2e84 ]
 echo "private_package=verified|nevra=$pkg-26.1.0-1.aarch64|paths=18|production=test-only"
 cat > "$w/run-view" <<'VIEW'
set -eu
mount --make-rprivate /
mount --bind /usr/libexec "$PWD/lower"
mount -t overlay -o "ro,lowerdir=$PWD/test-root/usr/libexec:$PWD/lower" overlay /usr/libexec
prefix=/usr/libexec/marble-turnip
(cd "$prefix";/usr/libexec/marble-official/busybox sha256sum -s -c SHA256SUMS)
[ "$(findmnt -rn -o FSTYPE --target "$prefix")" = overlay ]
exec runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C HOME="$PWD/runtime" XDG_RUNTIME_DIR="$PWD/runtime" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$PWD/runtime/no-system-bus" DBUS_SESSION_BUS_ADDRESS="unix:path=$PWD/runtime/no-session-bus" sh "$PWD/launch" "$1"
VIEW
 cat > "$w/launch" <<'CLIENT'
set -eu
[ "$(id -u)" != 0 ]
. /usr/libexec/marble-turnip/wayland-client.env
case "$1" in
 warm|cold|finish|empty) export EGL_PLATFORM=surfaceless;unset MESA_VK_WSI_DEBUG;exec "$PWD/frames" "$1";;
 egl) exec "$PWD/wayland-test";;
 qml) exec "$PWD/qt-server";;
 *)exit 2;;
esac
CLIENT
 chmod 644 launch
}
db(){
 [ "$root" = "$w/test-root" ] && [ ! -L "$root" ] && [ "$PWD" = "$w" ] ||exit 31
 [ "$(findmnt -rn -o FSTYPE --target "$root")" = tmpfs ] ||exit 32
 case "$1" in -qa|-V) ;;-e|-i) set -- "$@" --noscripts --notriggers;;*)exit 33;;esac
 "$bb" timeout -k 1 20 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
runtime_case(){
 for job in empty warm cold finish egl qml;do
  is_idle
  phase "pkg-$job"
  rc=0
  "$bb" timeout -k 1 17 unshare -m --propagation private sh "$w/run-view" "$job" > "$job.out" 2>"$job.err" ||rc=$?
  cat "$job.out"
  cat "$job.err"
  echo "test=pkg-$job|rc=$rc"
  [ "$rc" -eq 0 ] && [ ! -e "$path" ] ||exit 34
  case "$job" in
   egl|qml) [ ! -s "$job.err" ] ||exit 38;;
   *) [ "$(cat "$job.err")" = 'renderer=zink Vulkan 1.4(Turnip Adreno (TM) 725 (MESA_TURNIP))' ] ||exit 39;;
  esac
  [ -z "$(tr -d ' 0\n' < "$kg/gpufaults")" ] ||exit 35
  sleep 0.5
  counters "pkg-$job"
 done
}
rollback_package(){
 db -e --test "$pkg"
 db -e "$pkg"
 db -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > "$w/restored"
 cmp "$w/initial" "$w/restored"
 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort > "$w/actual"
 cmp "$w/initial" "$w/actual"
 [ ! -e "$root$path" ] && [ ! -e "$path" ] || exit 36
 echo "rollback_package=pass|headers=$(wc -l < "$w/actual")|production=unchanged"
}
