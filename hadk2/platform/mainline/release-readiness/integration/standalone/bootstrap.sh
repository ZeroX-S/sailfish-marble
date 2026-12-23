#!/bin/bash
# Extract the package manager and its runtime only, without using a prior SFOS root.
set -euo pipefail
umask 077
export LC_ALL=C
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+/standalone$ && $(pwd -P) = "$PWD" && "$(id -u)" != 0 ]]
target=${1:-bootstrap}
[[ "$target" =~ ^bootstrap[0-9]*$ && ! -e "$target" && ! -L "$target" ]]
sha256sum --strict -c - <<'PINS'
f4425e1b53d0865ca33e8562900d4f9df379f4e9dae067955eb91884135d4f3f  SHA256SUMS
c37d92b73d1b15f91fb468f4795467ae67cc83b7ec5578e6f3873f19320dc511  expected.tsv
PINS
sha256sum --quiet -c SHA256SUMS
[ "$(find data -type f -name '*.rpm'|wc -l)" -eq 794 ]
[ -z "$(find data -type l -print -quit)" ]
rpm -qp --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n' data/*.rpm |sort >observed.tsv
cmp expected.tsv observed.tsv
mkdir "$target"
for name in setup filesystem glibc libacl libarchive libcap liblua libselinux libxml2 libzstd openssl-libs pcre2 popt bzip2-libs db4 xz-libs zlib rpm busybox busybox-symlinks-bash busybox-symlinks-coreutils busybox-symlinks-sed busybox-symlinks-grep busybox-symlinks-findutils shadow-utils libxcrypt libsepol glibc-common gawk;do
 line=$(awk -v n="$name" '$1==n{print NR}' expected.tsv)
 [[ "$line" =~ ^[0-9]+$ ]]
 f=$(sed -n "${line}p" SHA256SUMS|cut -c67-)
 echo "$name $f"
 rpm2cpio "$f" |(cd "$target";cpio -idmu --quiet --no-absolute-filenames)
done
[ -z "$(find "$target" -type b -o -type c -o -type s)" ]
[ ! -e "$target"/target ] && [ ! -L "$target"/target ] ||exit 3
mkdir "$target"/{target,packages}
sudo -n chroot "$target" /usr/bin/rpm --version
[ "$(sudo -n chroot "$target" /usr/bin/rpm --eval '%{_db_backend}')" = ndb ]
sudo -n chroot "$target" /bin/sh -c 'command -v xargs && command -v useradd && command -v groupadd || exit 8;echo package_manager=ready'
