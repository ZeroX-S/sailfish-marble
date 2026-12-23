#!/bin/sh
# Only on the ephemeral QEMU disk. Use the installed SFOS daemons without
# tying any real devices or the user's settings to the test.
set -eu
grep -qw 'marble_offline=1' /proc/cmdline
[ "$(tr -d '\000' </proc/device-tree/compatible)" = linux,dummy-virt ]
[ -d /marble-lab ] && [ ! -e /sys/class/power_supply/qcom-battmgr-bat ] ||exit 5
[ "$(rpm -q adaptation-marble-mce-memory)" = adaptation-marble-mce-memory-0.1-2.hadk2.3.aarch64 ]
echo "93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c  /usr/lib64/mce/modules/marble-mempsi.so"|sha256sum -c -
rpm -V --noscripts adaptation-marble-mce-memory
mkdir -p /dev/input /run/dbus /run/mce /run/dsme /var/lib/mce /var/lib/dsme
cat > /run/lab.conf <<'CONF'
<busconfig><type>system</type><listen>unix:path=/run/dbus/marble_lab_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
CONF
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/marble_lab_socket
dbus-daemon --config-file=/run/lab.conf --fork --nopidfile
# Limit this offline service to memory providers. There is no display,
# phone modem, power key, radio session or audio device on this test rig.
printf '[Modules]\nModules=memnotify;mempressure;marble-mempsi;\n' >/etc/mce/99-test.ini
/usr/libexec/marble-official/mce/mce --force-stderr -v >/run/lab-mce.log 2>&1 &
pid=$!
sleep 2
kill -0 "$pid" || { tail -8 /run/lab-mce.log;exit 10; }
grep -Fq '/marble-mempsi.so' /proc/$pid/maps
psi=$(stat -Lc %d:%i /proc/pressure/memory)
n=0
for f in /proc/$pid/fd/*;do
 [ "$(stat -Lc %d:%i "$f" 2>/dev/null||:)" != "$psi" ] || n=$((n+1))
done
[ "$n" -eq 2 ] || { echo "psi_fds=$n";exit 11; }
mem=$(gdbus call --system --timeout 2 -d com.nokia.mce -o /com/nokia/mce/request -m com.nokia.mce.request.get_memory_level)
echo "qemu_memory=$mem|fd_count=$n"
[ "$mem" = "('normal',)" ]
[ "$(cat /sys/power/autosleep)" = off ]
