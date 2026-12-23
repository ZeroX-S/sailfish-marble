#!/bin/sh
# Normalize the stock Marble policy for the AArch64 Android 12.1 compiler.
set -eu
export LC_ALL=C

if [ "$#" -ne 1 ] || [ ! -f "$1" ] || [ -L "$1" ]; then
    printf 'Usage: %s stock-qcrilnr.policy > arm64-qcrilnr.policy\n' "$0" >&2
    exit 2
fi

stock_sha=7f5b446d78c61b120e30f05a57387b3c7a88cd6c9056845321b4a38544cffd58
actual_sha=$(sha256sum "$1")
if [ "${actual_sha%% *}" != "$stock_sha" ]; then
    printf '%s\n' 'Unexpected stock QCRIL policy' >&2
    exit 1
fi

# AArch64 already lists the sendto and recvfrom syscalls used by Bionic.
# Keep the first identical epoll_pwait rule and all other policy lines.
awk '
    /^epoll_pwait: 1$/ {
        if (seen_epoll_pwait++) next
    }
    /^(send|recv): 1$/ { next }
    { print }
' "$1"
