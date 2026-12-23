#!/bin/bash
# Non-mutating builder status query, safe both during and after compilation.
set -euo pipefail
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+$ ]]
d=$(sed -n 's/^scratch=//p' clean-19.log)
[[ "$d" =~ ^/var/tmp/marble-clean\.[a-zA-Z0-9]+$ && ! -L "$d" ]]
tail -4 clean-19.log
if ! grep -q '^result=' clean-19.log;then
 systemctl --user show marble-kernel-rebuild19 -p ActiveState -p SubState -p CPUUsageNSec
fi
if [ -f "$d/power-abi/build.log" ];then
 awk '/^  CC /{cc++}/warning:/{w++}/error:/{e++}END{print "compiler_lines=" cc+0 "|warnings=" w+0 "|errors=" e+0}' "$d/power-abi/build.log"
 tail -5 "$d/power-abi/build.log"
fi
