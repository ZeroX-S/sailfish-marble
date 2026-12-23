#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# The KGSL device node can appear before adreno_bind() completes.
# This helper is only a short readiness hint. The original probe is mandatory.
set -eu
export LC_ALL=C
tries=0
while [ "$tries" -lt 25 ]; do
    # Use only the most recent init in the current boot, never the generic
    # "KGSL Ready" marker published before the GPU component binds.
    if dmesg 2>/dev/null | awk '
        /boot_kpi: M - DRIVER KGSL Init[[:space:]]*$/ { ready = 0 }
        /boot_kpi: M - DRIVER GPU Ready[[:space:]]*$/ { ready = 1 }
        END { exit !ready }
    '; then
        printf 'marble_kgsl_wait=ready|polls=%s\n' "$((tries+1))"
        exit 0
    fi
    tries=$((tries+1))
    [ "$tries" -ge 25 ] || sleep 0.05
done
exit 1
