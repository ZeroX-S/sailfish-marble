#!/bin/sh
set -eu
cd /run
[ ! -e /dev/sda ] && [ ! -e /dev/kgsl-3d0 ] && [ ! -e /sys/class/udc ] || exit 1
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
cat >/run/private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
mkdir -p /run/systemd/users /run/systemd/seats /run/systemd/sessions /run/systemd/machines /run/systemd/units /run/systemd/system
touch /run/systemd/boot-status/init-done
for tree in stock baseline candidate;do
 case "$tree" in
 stock) cmd=/usr/sbin/usb_moded;;
 *) cmd=/run/bin/$tree;;
 esac
 "$cmd" -v
 "$cmd" -I > "/run/$tree.methods"
 "$cmd" -B > "/run/$tree.policy"
 cmp /run/stock.methods "/run/$tree.methods"; cmp /run/stock.policy "/run/$tree.policy"
 sha256sum "$cmd"
done
m=/etc/usb-moded/dyn-modes
test_case(){
 label=$1
 cmd=$2
 expected=$3
 echo "test=$label"
 "$cmd" -T -D -f >/run/events 2>&1 &
 pid=$!
 i=0
 while [ "$i" -le 40 ];do
    if ! kill -0 "$pid" 2>/dev/null;then break;fi
    if list=$(busctl --system --no-pager --timeout=3 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded get_modes 2>/dev/null);then
        echo "list=$list"
        [ "$list" = "s \"$expected\"" ] || exit 11
        kill -TERM "$pid"
        wait "$pid" || :
        echo "ok=$label"
        return 0
    fi
    i=$((i+1))
    sleep 0.1
 done
 tail -32 /run/events
 exit 12
}
pkg=adaptation-marble-usb-modes
rpm -qa --qf '%{NEVRA} %{SHA1HEADER}\n' |sort > /run/original
[ "$(wc -l </run/original)" -eq 795 ]
sha256sum "$m"/*.ini /usr/sbin/usb_moded /usr/lib/systemd/system/usb-moded.service >/run/static
rpm -i --test /run/candidate.rpm
rpm -i /run/candidate.rpm
rpm -V --noscripts "$pkg"
path=/usr/libexec/marble-usb/usb_moded
cmp "$path" /run/bin/candidate
file=/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
grep '^ExecStart=/' "$file" |sed 's|/usr/libexec/marble-usb/usb_moded|/usr/sbin/usb_moded|' > /run/command
grep '^ExecStart=/' /usr/lib/systemd/system/usb-moded.service |cmp - /run/command
echo "package_installed=pass|original=795"
many='developer_mode, developer_mode, developer_mode, mtp_mode, charging_only'
pair='developer_mode, developer_mode, mtp_mode, charging_only'
one='developer_mode, mtp_mode, charging_only'
test_case lab-stock /usr/sbin/usb_moded "$many"
test_case lab-rebuild /run/bin/baseline "$many"
test_case lab-fixed "$path" "$one"
mv "$m/developer_mode.ini" /run/generic.ini
test_case phone-stock /usr/sbin/usb_moded "$pair"
test_case phone-rebuild /run/bin/baseline "$pair"
test_case phone-fixed "$path" "$one"
mv "$m/00-marble-official-developer.ini" /run/marble.ini
test_case unmodified-legacy /run/bin/candidate "$one"
cp /run/marble.ini "$m/00-marble-official-developer.ini"
sed -i 's/usb0/other0/' "$m/00-marble-official-developer.ini"
test_case unknown-board /run/bin/candidate "$pair"

mv /run/generic.ini "$m/developer_mode.ini"
mv /run/marble.ini "$m/00-marble-official-developer.ini"
rpm -e --test "$pkg"
rpm -e "$pkg"
[ ! -e "$path" ] && [ ! -e "$file" ] || exit 61
rpm -qa --qf '%{NEVRA} %{SHA1HEADER}\n' |sort |cmp - /run/original
sha256sum -c /run/static
test_case lab-restored /usr/sbin/usb_moded "$many"
echo "package_rollback=pass|restored=795"
