#!/bin/bash
# Builder only. Never start a second base kernel build. Check the live job,
# then its completion record, then the image/config/module metadata.
set -euo pipefail
unit=${1:?builder unit}
wanted=${2:?expected invocation}
[[ "$unit" == marble-kabi-build-*.service && "$wanted" =~ ^[a-f0-9]{32}$ ]]
printf 'tracking=%s|invocation=%s\n' "$unit" "$wanted"
while :;do
 state=$(systemctl --user show "$unit" -p ActiveState --value)
 case "$state" in
  active|activating|deactivating)
   current=$(systemctl --user show "$unit" -p InvocationID --value)
   [ -z "$current" ] || [ "$current" = "$wanted" ] || exit 8
   sleep 30;;
  inactive) break;;
  *) echo "base_aborted=$state";exit 9;;
 esac
done
grep -Fxq 'linux_build=pass' build.log
grep -Fxq 'result=0' build.log
echo 'base_completed=verified'
exec bash rebuild/assemble.sh
