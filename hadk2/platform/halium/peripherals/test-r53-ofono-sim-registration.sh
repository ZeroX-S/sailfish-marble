#!/bin/bash
# Run once on a fresh R53 7.2.8 boot with the matching Type-C radio service active.
set -euo pipefail
if [[ $# != 1 ]]; then
    printf 'Usage: %s PRIMARY_BOOT_SESSION | --live\n' "$0" >&2
    printf 'Live mode requires MARBLE_PHONE_KNOWN_HOSTS. MARBLE_PHONE_HOST, MARBLE_PHONE_PORT and MARBLE_PHONE_IDENTITY override the transport defaults.\n' >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$(cd -- "$here/../../../../.." && pwd -P)
modem=${MARBLE_MODEM_RELEASE_DIR:-$root/work/marble-mainline/strict-halium/r53-modem-halium}
export MARBLE_QCRIL_TIPC_BUNDLE=${MARBLE_QCRIL_TIPC_BUNDLE:-$modem/tipc-local/matching-tipc}
export MARBLE_QCRIL_NETMGR_BUNDLE=${MARBLE_QCRIL_NETMGR_BUNDLE:-$modem/tipc-local/netmgr-socket-bundle}
export MARBLE_OFONO_BINDER_CONFIG=$here/marble-ofono-binder.conf
export MARBLE_OFONO_REGISTRATION_SECONDS=90
exec bash "$here/probe-phone-modem.sh" "$1" "${MARBLE_MODEM_FIRMWARE_ASSETS:-$modem/installed-v9-modem-assets}" \
    "$modem/tipc-local/matching-startup" \
    "${MARBLE_PHONE_IDENTITY:-$root/work/marble-mainline/phone-halium-5326-dev/session_key}" \
    --ofono-online-oem-tftp-file-shadow
