#!/usr/bin/env python3
"""Reuse the sealed service sandbox with paired candidate and control cases."""
import sys
from pathlib import Path
here=Path(__file__).resolve().parent

def patch(s,old,new):
    if s.count(old)!=1:raise ValueError(old)
    return s.replace(old,new)

def generate():
    src=(here/'phone.sh').read_text()
    src=patch(src,'cp measured "$r/run/"','''cp measured "$r/run/"
cp incoming "$r/run/candidate"
chmod 700 "$r/run/candidate"
cp -R samples "$r/run/"''')
    src=patch(src,"cat >view <<'VIEW'",'''[ -f "$PROBE" ] && [ ! -L "$PROBE" ]
echo 'ee4aed74d080dc5cfc0367de12bea10e035d95263f0f26ca658802eeff577432  incoming' > checksum
cp "$PROBE" incoming
sha256sum -c checksum
mkdir samples
cat /sys/class/typec/port0/data_role >samples/data_role
cat /sys/class/typec/port0/power_role >samples/power_role
cat /sys/class/power_supply/qcom-battmgr-usb/usb_type >samples/usb_type
cat /sys/class/power_supply/qcom-battmgr-usb/online >samples/online
grep -Fx '[host] device' samples/data_role
grep -Fx 'source [sink]' samples/power_role
grep -F '[SDP]' samples/usb_type
grep -Fx '1' samples/online
cat >view <<'VIEW' ''').replace("<<'VIEW' \n","<<'VIEW'\n")
    src=patch(src,'exec /usr/sbin/usb_moded -T -D','''exec "$MODE_BINARY" -T -D''')
    src=patch(src,'for sample in live dcp sdp absent;do',r'''port=/sys/class/typec/port0
bc=/sys/class/power_supply/qcom-battmgr-usb
mkdir -p "$port" "$bc"
for binary in /usr/sbin/usb_moded /run/candidate;do
 "$binary" -I > /run/current.api
 "$binary" -B > /run/current.bus
 if [ -e /run/stock.api ];then
    cmp /run/stock.api /run/current.api
    cmp /run/stock.bus /run/current.bus
 else
    cp /run/current.api /run/stock.api
    cp /run/current.bus /run/stock.bus
 fi
done
echo 'dbus_interface=identical|dbus_policy=identical'
for sample in stock live peripheral cdp dedicated unknown offline source missing no_partner supply_off dcp sdp pd pps alien settle_device settle_power settle_no_power settle_pd settle_host settle_no_change restored;do
 cp samples/data_role samples/power_role "$port/"
 cp samples/usb_type samples/online "$bc/"
 cp measured "$path/uevent"
 cp /etc/usb-moded/60-marble-configfs.ini /run/orig.ini
 export MODE_BINARY=/run/candidate
 expect=dedicated_charger
 target=
 case "$sample" in
 stock|restored) MODE_BINARY=/usr/sbin/usb_moded;expect=undefined;;
 live) :;;
 settle_host) echo 'host [device]' > "$port/data_role";;
 peripheral|cdp|dedicated|unknown|offline)
    echo 'host [device]' >"$port/data_role"
    case "$sample" in
     peripheral) expect=charging_only;target=charging_only_fallback;;
     cdp) echo 'SDP DCP [CDP]' >"$bc/usb_type";expect=charging_only;target=charging_only_fallback;;
     dedicated) echo 'SDP [DCP] CDP' >"$bc/usb_type";;
     unknown) echo '[Unknown] SDP DCP CDP' >"$bc/usb_type";;
     offline) echo 0 >"$bc/online";;
    esac;;
 source) echo '[source] sink' >"$port/power_role";expect=undefined;;
 missing) rm "$port/power_role" "$port/data_role";;
 no_partner) echo 'host device' >"$port/data_role";;
 supply_off) sed 's/^POWER_SUPPLY_ONLINE=1/POWER_SUPPLY_ONLINE=0/' measured >"$path/uevent";expect=undefined;;
 dcp) sed 's/^POWER_SUPPLY_USB_TYPE=.*/POWER_SUPPLY_USB_TYPE=[DCP]/' measured > "$path/uevent";;
 sdp|pd|pps)
    case "$sample" in sdp) type=SDP;;pd) type=PD;;pps) type=PD_PPS;;esac
    sed "s/^POWER_SUPPLY_USB_TYPE=.*/POWER_SUPPLY_USB_TYPE=[$type]/" measured >"$path/uevent"
    expect=charging_only;target=charging_only_fallback;;
 alien)
    mkdir -p /sys/devices/platform/other
    ln -s /sys/class/power_supply /sys/devices/platform/other/subsystem
    sed 's/^POWER_SUPPLY_NAME=.*/POWER_SUPPLY_NAME=other/' measured >/sys/devices/platform/other/uevent
    ln -s /sys/devices/platform/other /sys/class/power_supply/other
    sed 's@/sys/class/power_supply/ucsi-source-psy-pmic_glink.ucsi.01@/sys/class/power_supply/other@' /run/orig.ini >/etc/usb-moded/60-marble-configfs.ini
    expect=undefined;;
 esac
 echo "input=$sample|program=$MODE_BINARY|power=$(cat "$port/power_role" 2>/dev/null || echo missing)|data=$(cat "$port/data_role" 2>/dev/null || echo missing)|bc=$(cat "$bc/usb_type")|bc_online=$(cat "$bc/online")"
 if [ -z "$target" ];then target=$expect;fi''')
    start=src.index('\n case "$sample" in\n live) cp measured')
    end=src.index('\n echo "sample=$sample"',start)
    src=src[:start]+src[end:]
    src=patch(src," sleep 1\n"," sleep 0.55\n")
    src=patch(src,'grep -Ei \'charger device','grep -Ei \'marble type C:|charger device')
    src=patch(src,'/run/hw|cut -c1-194 |head -22',r'''/run/hw|cut -c1-194 |head -22
 if grep -Eq 'Forcing USB state|failed to activate charging' /run/hw;then exit 50;fi
 modes=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded get_modes)
 echo "list=$modes"
 case "$sample" in
  stock|restored) [ "$modes" = 's "developer_mode, developer_mode, mtp_mode, charging_only"' ] || exit 84;;
  *) [ "$modes" = 's "developer_mode, mtp_mode, charging_only"' ] || exit 85;;
 esac''')
    src=patch(src,'   echo "reply=$m|$reply"',r'''   echo "reply=$m|$reply"
   case "$m" in mode_request) want=$expect;; *)want=$target;;esac
   if [ "$reply" != "s \"$want\"" ];then echo "unexpected=$sample|$m|expected=$want";exit 51;fi''')
    src=patch(src,' echo "stopped=$sample"',r''' mv /run/orig.ini /etc/usb-moded/60-marble-configfs.ini
 echo "stopped=$sample"''')
    src=patch(src,'timeout -k 2 25 unshare','timeout -k 2 38 unshare')
    src=patch(src, ' grep -Fxq \'privileged=0\' /run/hw', ' grep -Fxq \'privileged=0\' /run/hw\n'+(here/'settle.sh').read_text().rstrip())
    src=patch(src,'   echo "samples=', '   echo "settled_usb_type=$(grep ^POWER_SUPPLY_USB_TYPE= "$path/uevent"|cut -c23-)"\n   echo "samples=')
    return src
if __name__=='__main__':sys.stdout.write(generate())

