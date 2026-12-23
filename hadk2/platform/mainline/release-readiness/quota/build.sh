#!/bin/bash
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
[ "$(uname -m)" = aarch64 ]
for n in 1 2;do
 gcc -static -Os -s -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fstack-protector-strong -Wl,-z,now,-z,relro -o "account$n" account.c
done
cmp account1 account2
readelf -h account1 |grep AArch64
sha256sum account.c account1
