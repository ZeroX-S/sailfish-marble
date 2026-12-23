#!/bin/bash
# Wait only for the specific build that produced the module-set evidence.
set -euo pipefail
unit=${1:?builder unit}
wanted=${2:?expected invocation}
[[ "$unit" == marble-kabi-board-*.service && "$wanted" =~ ^[a-f0-9]{32}$ ]]
printf 'tracking=%s|invocation=%s\n' "$unit" "$wanted"
while :;do
 state=$(systemctl --user show "$unit" -p ActiveState --value)
 case "$state" in
  active|activating|deactivating)
   current=$(systemctl --user show "$unit" -p InvocationID --value)
   [ -z "$current" ] || [ "$current" = "$wanted" ] || exit 8
   sleep 35;;
  inactive) break;;
  *) echo "board_aborted=$state";exit 9;;
 esac
done
exec bash rebuild/stage-loaders.sh
