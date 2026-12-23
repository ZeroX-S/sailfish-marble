#!/bin/sh
# Manager-side parser only. No control socket or unit execution.
set -eu
cd /run
[ "$(ls -A /sys)" = fs ] && [ "$(ls -A /sys/fs)" = cgroup ] && [ ! -e /run/systemd ] && [ ! -e /run/dbus ] && [ ! -e /dev/block ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
echo "scope=parser|cgroup=own|generators=0|caps=0|bus=none|network=lo|uid=$(id -u)"
u=droid-hal-init.service
a=/run/package/usr/bin/systemd-analyze
export SYSTEMD_UNIT_PATH=/etc/systemd/system:/run/units:/usr/lib/systemd/system
export SYSTEMD_LOG_TARGET=console SYSTEMD_LOG_LEVEL=debug SYSTEMD_COLORS=0
testcase(){
 rc=0
 "$a" --generators=no --man=no verify "/run/units/$u" > "$1.log" 2>&1 ||rc=$?
 echo "case=$1|status=$rc|lines=$(wc -l < "$1.log")"
 grep -E 'DropIn Path: |Command Line: |not executable:|Unknown lvalue|Failed to load configuration:|^.*[Ff]ailed to initialize' "$1.log"|cut -c1-189 ||:
 echo "status_end=$1"
 case "$1" in negative) [ "$rc" = 1 ] && grep -q 'Command /test/does-not-exist is not executable' "$1.log" ||exit 56;;
  *) [ "$rc" = 0 ] ||exit 57;;
 esac
}
drop="units/$u.d/zzz-marble-hardware-policy.conf"
testcase original
cp policy.conf "$drop"
testcase candidate
printf '\n[Service]\nExecStart=\nExecStart=/test/does-not-exist\n' >> "$drop"
testcase negative
mv "$drop" /test/invalid
testcase reverted
echo 'verified_units=4|execution=0|invalid_target_refused=1'
