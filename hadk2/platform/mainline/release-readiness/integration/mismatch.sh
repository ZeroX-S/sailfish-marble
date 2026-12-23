#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
n=jolla-developer-mode
rpm -q --qf '%{NEVRA}|%{SHA1HEADER}|%{SIZE}|%{BUILDTIME}|%{SOURCERPM}\n' "$n"
rpm -q --qf '[%{FILENAMES}\t%{FILEMODES:octal}\t%{FILEDIGESTS}\t%{FILELINKTOS}\n]' "$n"
rpm -qR "$n"|sort
rpm -q --scripts "$n"|sha256sum
rpm -V --noscripts "$n"
