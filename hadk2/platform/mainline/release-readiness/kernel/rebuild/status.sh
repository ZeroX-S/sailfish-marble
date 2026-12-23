#!/bin/bash
# For the macOS host, verify live systemd state and logs from the same job.
set -euo pipefail
n=${1:?path to local kernel-abi-20261218 records}
d=$(cat "$n/builder")
[[ "$d" = /var/tmp/marble-kabi.* ]]
limactl shell marble-hadk -- bash -s -- "$d" "$(cat "$n/unit")" "$(cat "$n/board-unit")" "$(cat "$n/loader-unit")" <<'END'
set -euo pipefail
cd "$1";shift
date -u '+checked=%FT%TZ'
for unit in "$@";do
 printf '%s|' "$unit"
 systemctl --user show "$unit" -p ActiveState -p SubState -p MainPID -p InvocationID -p Result -p ExecMainStatus 2>/dev/null |tr '\n' '|' || :
 echo
done
printf 'base_objects='
find obj -name '*.o' -type f |wc -l
for f in build.log follow.log staging.log;do
 echo "$f rows=$(wc -l <"$f")"
 grep -E -i 'error:|warning:|^result=|^board_result=|^board_config=|^built_modules=|^acceptance=|^linux_build=|^abi_gate=|^loader_stage=|no rule to make|failed|^make[^ ]*: \*\*\*' "$f"|tail -6 || :
 tail -4 "$f"
done
df -hk .|tail -1
END
