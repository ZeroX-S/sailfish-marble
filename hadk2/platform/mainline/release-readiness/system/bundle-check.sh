#!/bin/sh
# Read-only on the production root. Test dependency resolution there.
# All file operations and lifecycle replays use a temporary RPM root on tmpfs.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
owners(){
 for s in dsme-server mce sensorfwd lipstick pulseaudio; do pidof "$s"||return 1;done
 systemctl show marble-halium-camera.service -p MainPID
}
old=$(owners)
w=$(mktemp -d /run/marble-audit-bundle.XXXXXXXX)
trap 'cd /;rm -rf -- "$w"' EXIT
cd "$w"
[ "$(findmnt -nr -o FSTYPE --target .)" = tmpfs ]
tar -xf "$PROBE"
sha256sum -c rc1-rpms.sha256
[ "$(wc -l < rc1-rpms.sha256)" -eq 7 ]
rpm -K --nosignature *.rpm
set --
for f in ./*.rpm;do
 n=$(rpm -qp --qf '%{NEVRA}' "$f")
 [ "$f" = "./$n.rpm" ]
 [ "$(rpm -q "$n")" = "$n" ]
 set -- "$@" "$n"
done
[ "$#" = 7 ]
rpm -V --noscripts "$@"
rpm -e --test "$@"
rpm -Uvh --test --replacepkgs ./*.rpm
mkdir trial
trial(){
 rpm --root "$w/trial" --noscripts --notriggers --nodeps "$@"
}
rpm --root "$w/trial" --initdb
for round in 1 2;do
 trial -i ./*.rpm
 trial -V "$@"
 n=0
 rpm -qpl ./*.rpm|LC_ALL=C sort -u > paths
 while IFS= read -r f;do
  if [ -L "trial$f" ];then
    [ -L "$f" ] && [ "$(readlink "trial$f")" = "$(readlink "$f")" ] || exit 4
  elif [ -f "trial$f" ];then
    [ ! -L "$f" ] && cmp "trial$f" "$f" || exit 5
  else
    [ -d "trial$f" ] && [ -d "$f" ] || exit 6
  fi
  [ "$(stat -c '%a:%u:%g' "trial$f")" = "$(stat -c '%a:%u:%g' "$f")" ]
  n=$((n+1))
 done <paths
 [ "$n" -ge 10 ]
 trial -e "$@"
 [ "$(rpm --root "$w/trial" -qa|wc -l)" = 0 ]
 while IFS= read -r f;do
  [ ! -e "trial$f" ] && [ ! -L "trial$f" ] || exit 7
 done <paths
 echo "isolated_round=$round|rpms=7|paths=$n|contents=match|erase=clean|scope=payload-no-scripts"
done
[ "$(owners)" = "$old" ]
rpm -V --noscripts "$@"
echo 'combined_bundle=pass|production=verification-and-tests-only|owners=unchanged'
