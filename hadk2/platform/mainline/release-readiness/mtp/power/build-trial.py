#!/usr/bin/env python3
"""Narrow the existing full verification script to the release-4 RAM trial."""
from pathlib import Path
import hashlib,sys
here=Path(__file__).resolve().parent
bundle='d85db08e93b93d3b24987417cee662956034ed4e5c967250525be11b540984f5'
def replace(s,old,new,n=1):
    if s.count(old)!=n:raise ValueError(old)
    return s.replace(old,new)
def compose():
    template=here.parents[1]/'board-packages/phone-trial.sh'
    if hashlib.sha256(template.read_bytes()).hexdigest()!='3392631030fe22309d73e5a1744165b50bb49ddca21670771aea85489029aa40':raise ValueError(template)
    s=template.read_text()
    s=s[:s.index('hyb_old=')]+'''[ "$(sha256sum "$PROBE"|cut -d' ' -f1)" = '''+bundle+''' ] || exit 10
abi=hadk2
hyb_old='hybris/old/*.rpm'
hyb_new='hybris/new/*.rpm'
hyb_names=
rpm_count=95
usb=adaptation-marble-usb-modes
usbfile=/usr/libexec/marble-usb/usb_moded
dropin=/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
[ ! -e "$usbfile" ] && [ ! -e "$dropin" ] && [ ! -L "$usbfile" ] && [ ! -L "$dropin" ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 370 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)" -ge 50 ]
echo "before_temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
'''+s[s.index('v=7.2.8-'):]
    s=replace(s,'if [ "$rpm_count" = 94 ]','if [ "$rpm_count" = 95 ]',4)
    s=replace(s,'for p in lipstick pulseaudio sensorfwd dsme-server mce;', 'for p in lipstick pulseaudio sensorfwd dsme-server mce usb_moded;')
    s=replace(s,'echo "cleanup=$res"','''[ ! -e "$usbfile" ] && [ ! -e "$dropin" ] || res=87
 echo "after_temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
 echo "cleanup=$res"''')
    s=s[:s.index('# --test only.')]+'''# Every upgrade runs against a private RPM root, including the dry runs.
'''+s[s.index('"$bb" timeout -k 2 18 rpmdb --exportdb'):]
    s=replace(s,'-V $names "$kernel" $hyb_names','-V $names "$kernel" "$usb" $hyb_names')
    s=replace(s,' echo "board=${root##*/}|rpm_verify=41|',''' [ "$(db -q --qf '%{NEVRA}' "$usb")" = "$usb-0.86.0+mer71-2.aarch64" ]
 [ "$(db -q --qf '%{SHA1HEADER}' "$usb")" = 59e748da2c516160d69459317a252de776f54756 ]
 [ "$(db -q --qf '%{VERSION}-%{RELEASE}' adaptation-marble-dsme-temperature)" = 0.1-1.hadk2.4 ]
 (
  cd "$root"
  "$bb" sha256sum -c - <<'PAIR'
ee4aed74d080dc5cfc0367de12bea10e035d95263f0f26ca658802eeff577432  usr/libexec/marble-usb/usb_moded
711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f  usr/lib64/dsme/marble-iphb.so
PAIR
 )
 db -qa --qf "$qf" |sort > "$w/installed-${root##*/}"
 [ "$(wc -l < "$w/installed-${root##*/}")" -eq 797 ]
 echo "board=${root##*/}|rpm_verify=42|''')
    s=replace(s,'db -U --oldpackage --test old/*.rpm $hyb_old','''db -e --test "$usb"
db -e "$usb"
[ ! -e "$root$usbfile" ] && [ ! -e "$root$dropin" ]
db -U --oldpackage --test old/*.rpm $hyb_old''')
    s=replace(s,'db -e --test $names "$conf" "$kernel"','db -e --test $names "$conf" "$kernel" "$usb"')
    s=replace(s,'db -e $names "$conf" "$kernel"','db -e $names "$conf" "$kernel" "$usb"')
    s=replace(s,'rpm_install_verify_erase=42','rpm_install_verify_erase=43')
    s+="""
for branch in clean upgrade;do
 grep -v '^droid-config-halium-marble-' "$w/installed-$branch" >"$w/check-$branch"
done
cmp "$w/check-clean" "$w/check-upgrade"
echo "mobile_pair=verified|headers=797|common=796|substitution=droid-config-halium-marble|candidate_only=48|hybris=6"
"""
    return s
if __name__=='__main__':sys.stdout.write(compose())
