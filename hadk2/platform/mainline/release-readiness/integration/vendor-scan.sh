#!/bin/bash
# Offline factory files only, no Android processes or user /data.
set -euo pipefail
umask 077
[[ "$PWD" = /var/tmp/marble-kabi.*/integration ]]
d=$(mktemp -d "$PWD/scan.XXXXXXXX")
trap 'rm -rf -- "$d"' EXIT
tar -C "$d" -xf - vendor.img odm.img
cd "$d"
sha256sum -c - <<'SUM'
93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59  vendor.img
d15bf0ca71d23b2f5e10391eb1f18ac772140a439c710c1d152ae89257beccdc  odm.img
SUM
for name in vendor odm;do
 fsck.erofs --extract="$d/$name" "$d/$name.img" > "$name.log" 2>&1 || { head "$name.log";exit 3; }
 echo "partition=$name|file_count=$(find "$name" -type f|wc -l)"
 grep -E '^ro[.]product[.](vendor|odm)[.](model|device|name)=' "$name/build.prop" || :
 find "$name" -type f |grep -iE '(^|/)([^/]*([.]light(s|)[.@]|lights[-.]|light[-.]service|[-_.]fm[._-]|fmradio|fm_qsoc|fm-hci|fm_hci|libfm|qcomfm|libqcomfm|fmtest|broadcast(radio|_radio)|notification[-_]?led|aw20(12|13|15|16))[^/]*)$'|sort || :
 find "$name" -type f \( -name '*.xml' -o -name '*.rc' -o -name '*.prop' -o -name '*.conf' \) -print0 |xargs -0 -r grep -iEn 'android[.]hardware[.](broadcastradio|light|fm)|qti[.]hardware[.]fm|qcom[.]fm[.]|(^|[.])fmradio|(^|\s|/)fm_hci|/dev/radio[0-9]|(AUDIO_DEVICE_(OUT_FM|IN_FM_TUNER))|/sys/class/leds/(red|green|blue|white|rgb|indicator|notification)|persist.*fm[.]|ro[.]vendor[.]fm'|cut -c1-150|head -80 || :
 for bin in "$name"/bin/hw/*light* "$name"/lib64/hw/lights.*so;do
  [ -f "$bin" ] ||continue
  sha256sum "$bin"
  strings "$bin"|grep -iE '/sys/|NOTIFICATIONS|BATTERY|backlight|blink|BREATHING|persist\.(vendor|sys)|leds'|head -50 || :
 done
done
