#!/bin/bash
set -euo pipefail
cd power
sha256sum -c - <<'SUM'
62c301e8045a3357347421564b18f07efc5dbdf94da993f999396e686f28ab8c  libwakelock.c
c42e9e14430234d228aa7b798e5db0d0dd31f855eedbcd0e0aa5d4c37cd45192  libwakelock.h
5bf8414ef2f2d08c244ec5b11ef3a1317163ba57099a4e58e3183ae267871a93  musl-compatibility.h
SUM
gcc -Wall -Wextra -Werror -I. -O2 -static -o ../sleep-virt/automatic ../sleep-virt/automatic.c libwakelock.c
sha256sum ../sleep-virt/automatic
gcc -Wall -Wextra -Werror -I. -O2 -static -o ../sleep-virt/delayed ../sleep-virt/delayed.c libwakelock.c
sha256sum ../sleep-virt/delayed
