#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
[ "$#" = 1 ] || exit 2
LC_ALL=C awk '
    { sub(/\r$/, "") }
    /^[[:space:]]*socket[[:space:]]*:[[:space:]]*1[[:space:]]*(#.*)?$/ { unrestricted++; next }
    /^[[:space:]]*sigreturn[[:space:]]*:[[:space:]]*1[[:space:]]*(#.*)?$/ { legacy++; next }
    /^[[:space:]]*socket[[:space:]]*:/ {
        if ($0 !~ /^[[:space:]]*socket:[[:space:]]*arg0 == AF_UNIX \|\| arg0 == AF_QIPCRTR[[:space:]]*$/)
            invalid = 1
        restricted++
        print "socket: arg0 == AF_UNIX || arg0 == AF_QIPCRTR || arg0 == AF_INET || arg0 == AF_INET6"
        next
    }
    { print }
    END { if (invalid || restricted != 1 || unrestricted != 1 || legacy != 1) exit 1 }
' "$1"
