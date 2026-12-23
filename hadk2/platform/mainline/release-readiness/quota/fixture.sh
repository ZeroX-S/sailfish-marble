#!/bin/bash
set -euo pipefail
umask 077
[[ "$PWD" = /var/tmp/marble-kabi.*/quota-test-v3 ]]
test ! -e blank.ext4 && test ! -L blank.ext4
gcc -static -Os -s -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fstack-protector-strong -Wl,-z,now,-z,relro -o guest-policy guest-policy.c
truncate -s 512M blank.ext4
test -f blank.ext4 && test ! -b blank.ext4
mkfs.ext4 -q -b 4096 -O quota,^extent,^64bit -L quota-lab blank.ext4
e2fsck -fn blank.ext4
dumpe2fs -h blank.ext4 |grep -Ei 'features|quota|Block size'
gzip -1nc blank.ext4 >blank.ext4.gz
sha256sum blank.ext4 blank.ext4.gz guest-policy
