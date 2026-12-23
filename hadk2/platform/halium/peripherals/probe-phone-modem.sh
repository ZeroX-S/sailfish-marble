#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail

if (( $# < 4 || $# > 6 )); then
    printf 'Usage: %s TRIAL_OUTPUT|--live VERIFIED_ASSETS BUILD_OUTPUT SSH_IDENTITY [MODE [1.2|1.5|1.6]]\n' "$0" >&2
    printf '%s\n' 'Modes include --qmi, --qmi-online, --qmi-online-file-shadow, --qmi-online-ipa,' \
        '--qmi-uim-power, --qmi-online-oem-tftp, --qmi-online-oem-tftp-file-shadow, --qmi-mm-diagnostic,' \
        '--qcril, --qcril-passive-oem-tftp-file-shadow, --qcril-client-oem-tftp-file-shadow,' \
        '--ofono, --ofono-online, --ofono-online-oem-tftp-file-shadow, --gnss, --geoclue, and --geoclue-gps.' \
        'A HIDL version applies to --qcril-client-oem-tftp-file-shadow.' >&2
    exit 2
fi
session=$1
assets=$2
build=$3
identity=$4
run_id=${MARBLE_MODEM_RUN_ID:-7b02612010000053}
[[ $run_id =~ ^[a-f0-9]{16}$ ]]
if [[ $run_id != 7b02612010000053 ]]; then
    [[ $session = --live ]]
fi
mode=${5:---qmi}
client_version=${6:-1.2}
case "$mode" in --qmi|--qmi-online|--qmi-online-file-shadow|--qmi-online-ipa|--qmi-uim-power|--qmi-online-oem-tftp|--qmi-online-oem-tftp-file-shadow|--qmi-mm-diagnostic|--qcril|--qcril-passive-oem-tftp-file-shadow|--qcril-client-oem-tftp-file-shadow|--ofono|--ofono-online|--ofono-online-oem-tftp-file-shadow|--gnss|--geoclue|--geoclue-gps) ;; *) exit 2 ;; esac
if (( $# == 6 )); then
    [[ $mode = --qcril-client-* && ( $client_version = 1.2 || $client_version = 1.5 || $client_version = 1.6 ) ]] || exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
host=192.168.231.1
port=2222
known_hosts=$session/boot/known_hosts
if [[ $session = --live ]]; then
    known_hosts=${MARBLE_PHONE_KNOWN_HOSTS:?Set MARBLE_PHONE_KNOWN_HOSTS to the pinned live phone host-key file}
    host=${MARBLE_PHONE_HOST:-$host}
    port=${MARBLE_PHONE_PORT:-$port}
else
    [[ -s $session/boot/status.log && -s $session/boot-launch.log ]]
    boot=$(sed -n 's/.*|boot_id=\([^|]*\)|.*/\1/p' "$session/boot/status.log")
    grep -Fq "marble_halium_development_probe=ready|id=7b02612010000053|boot_id=$boot|" "$session/boot-launch.log"
fi
[[ -s $known_hosts && -r $identity && $host =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ && $port =~ ^[0-9]+$ ]]
transport=(ssh -T -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes
    -o "UserKnownHostsFile=$known_hosts" -o ConnectTimeout=5 -o ServerAliveInterval=5
    -o ServerAliveCountMax=6 -i "$identity" -p "$port" "root@$host")
if [[ $session = --live ]]; then
    boot=$("${transport[@]}" "test \"\$(uname -r)\" = 7.2.8 && grep -qx '$run_id physical marble' /marble-net/mainline-identity && cat /proc/sys/kernel/random/boot_id" </dev/null)
fi
[[ $boot =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
(cd "$assets/root"; shasum -a 256 -c SHA256SUMS >/dev/null)
(cd "$assets/tqftp"; shasum -a 256 -c SHA256SUMS >/dev/null)
pack=$(mktemp -d "${TMPDIR:-/tmp}/marble-modem.XXXXXXXX")
trap 'rm -rf -- "$pack"' EXIT
install -m 0644 "$build/rmtfs_mem.ko" "$build/rmtfs-kernel-symbols" "$pack/"
cp -R "$assets/tqftp" "$pack/"
cp -R "$assets/root/"{lib,rmtfs,firmware} "$pack/"
mkdir "$pack/bin"
cp "$assets/root/bin/"{rmtfs,qrtr-lookup,qmicli} "$pack/bin/"
printf '%s\n' "$run_id" > "$pack/run-id"
cp "$here/phone-modem-shadow.sh" "$pack/phone.sh"
entries=(CHECKSUMS run-id phone.sh rmtfs_mem.ko rmtfs-kernel-symbols lib rmtfs firmware tqftp bin)
if [ "$mode" = --qmi-online ] || [ "$mode" = --qmi-online-file-shadow ] ||
    [ "$mode" = --qmi-online-ipa ] || [ "$mode" = --qmi-uim-power ] ||
    [[ $mode = --qmi-online-oem-tftp* ]]; then
    touch "$pack/enable-qmi-online-cycle"
    entries+=(enable-qmi-online-cycle)
fi
if [ "$mode" = --qmi-online-ipa ] || [ "$mode" = --qmi-uim-power ] ||
    [[ $mode = *-oem-tftp* || $mode = --ofono-online* ]] || [ "$mode" = --qmi-mm-diagnostic ]; then
    mkdir "$pack/ipa"
    install -m 0644 "$build/ipa/"{qmi_helpers.ko,ipa.ko} "$pack/ipa/"
    entries+=(ipa)
fi
if [[ $mode = *-oem-tftp || $mode = *-oem-tftp-file-shadow ]]; then
    install -m 0755 "$build/run-tftp-with-qrtr" "$here/stage-oem-tftp-rfs.sh" "$pack/"
    entries+=(run-tftp-with-qrtr stage-oem-tftp-rfs.sh)
fi
if [ "$mode" = --qmi-uim-power ]; then
    touch "$pack/enable-qmi-uim-power"
    entries+=(enable-qmi-uim-power)
fi
if [[ $mode = *-file-shadow ]] || [ "$mode" = --qmi-mm-diagnostic ]; then
    touch "$pack/enable-rmtfs-file-shadow"
    entries+=(enable-rmtfs-file-shadow)
fi
if [ "$mode" = --qmi-mm-diagnostic ]; then
    (cd "$build/mm-diagnostic"; shasum -a 256 -c SHA256SUMS >/dev/null)
    mkdir "$pack/mm"
    install -m 0755 "$build/mm-diagnostic/bin/ModemManager" "$pack/mm/"
    cp -R "$build/mm-diagnostic/"{lib,plugins} "$pack/mm/"
    install -m 0755 "$here/phone-mm-diagnostic.sh" "$pack/"
    entries+=(mm phone-mm-diagnostic.sh)
fi
if [[ $mode = --qcril* || $mode = --ofono* ]]; then
    radio_build=$build
    if [[ -n ${MARBLE_QCRIL_TIPC_BUNDLE:-} ]]; then
        radio_build=$MARBLE_QCRIL_TIPC_BUNDLE
        (cd "$radio_build"; shasum -a 256 -c SHA256SUMS >/dev/null)
        install -m 0644 "$radio_build/tipc.ko" "$radio_build/tipc-module.sha256" "$radio_build/tipc-imports" "$pack/"
        install -m 0755 "$radio_build/probe-radio-tipc-local" "$pack/"
        entries+=(tipc.ko tipc-module.sha256 tipc-imports probe-radio-tipc-local)
    fi
    install -m 0755 "$radio_build/run-radio-with-qrtr" "$here/phone-qcril-binder.sh" "$pack/"
    install -m 0755 "$here/prepare-qcril-arm64-policy.sh" "$pack/"
    install -m 0644 "$build/libminijail.so" "$pack/"
    entries+=(run-radio-with-qrtr phone-qcril-binder.sh prepare-qcril-arm64-policy.sh libminijail.so)
    if [[ -n ${MARBLE_QCRIL_NETMGR_BUNDLE:-} ]]; then
        [[ -n ${MARBLE_QCRIL_TIPC_BUNDLE:-} ]]
        netmgr=$MARBLE_QCRIL_NETMGR_BUNDLE
        (cd "$netmgr"; shasum -a 256 -c SHA256SUMS >/dev/null)
        install -m 0755 "$netmgr/run-netmgr-isolated" "$pack/"
        install -m 0444 "$netmgr/libmarble-netmgr-qrtr.so" "$netmgr/netmgrd-sha256" "$pack/"
        entries+=(run-netmgr-isolated libmarble-netmgr-qrtr.so netmgrd-sha256)
        if [[ -n ${MARBLE_QCRIL_TRACE_SOCKETS:-} ]]; then
            install -m 0755 "$MARBLE_QCRIL_TRACE_SOCKETS" "$pack/strace-netmgr"
            entries+=(strace-netmgr)
        fi
        if [[ $run_id = 7b02612010000054 && -n ${MARBLE_R54_CELLULAR_TOOLS:-} ]]; then
            tools=$MARBLE_R54_CELLULAR_TOOLS
            (cd "$tools"; shasum -a 256 -c SHA256SUMS >/dev/null)
            install -m 0755 "$tools/marble-netd-hal" "$tools/run-radio-with-qrtr" "$pack/"
            entries+=(marble-netd-hal)
        fi
    fi
fi
if [[ $mode = --qcril-passive-* || $mode = --qcril-client-* ]]; then
    touch "$pack/verify-qcril-passive"
    entries+=(verify-qcril-passive)
fi
if [[ $mode = --qcril-client-* ]]; then
    if [[ $client_version = 1.6 ]]; then
        install -m 0755 "$build/probe-radio-hidl16-callback" "$pack/probe-radio-client"
    else
        install -m 0755 "$build/probe-radio-client" "$pack/"
    fi
    printf '%s\n' "$client_version" > "$pack/radio-client-version"
    entries+=(probe-radio-client radio-client-version)
    if [[ -n ${MARBLE_QCRIL_TRACE_SOCKETS:-} ]]; then
        [[ $client_version = 1.6 && -f $MARBLE_QCRIL_TRACE_SOCKETS ]]
        install -m 0755 "$MARBLE_QCRIL_TRACE_SOCKETS" "$pack/strace-qcril-sockets"
        entries+=(strace-qcril-sockets)
    fi
fi
if [ "$mode" = --gnss ] || [ "$mode" = --geoclue ] || [ "$mode" = --geoclue-gps ]; then
    install -m 0755 "$here/phone-gnss-binder.sh" "$pack/"
    entries+=(phone-gnss-binder.sh)
fi
if [ "$mode" = --geoclue ] || [ "$mode" = --geoclue-gps ]; then
    install -m 0755 "$build/probe-geoclue-client" "$build/run-gnss-with-qrtr" "$pack/"
    entries+=(probe-geoclue-client run-gnss-with-qrtr)
fi
if [ "$mode" = --geoclue-gps ]; then
    install -m 0644 "$build/geoclue-gnss-hidl-discovery.so" "$pack/"
    touch "$pack/enable-geoclue-gps"
    entries+=(enable-geoclue-gps geoclue-gnss-hidl-discovery.so)
fi
if [[ $mode = --ofono* || ( $mode = --qcril-client-* && -n ${MARBLE_QCRIL_TIPC_BUNDLE:-} ) ]]; then
    install -m 0755 "$here/check-ofono-client.sh" "$pack/"
    entries+=(check-ofono-client.sh)
fi
if [[ $mode = --ofono-online* ]]; then
    touch "$pack/enable-ofono-online-cycle"
    entries+=(enable-ofono-online-cycle)
fi
if [[ $mode = --ofono* && -n ${MARBLE_OFONO_BINDER_CONFIG:-} ]]; then
    [[ -f $MARBLE_OFONO_BINDER_CONFIG ]]
    install -m 0444 "$MARBLE_OFONO_BINDER_CONFIG" "$pack/ofono-binder-test.conf"
    entries+=(ofono-binder-test.conf)
fi
if [[ $mode = --ofono* && -n ${MARBLE_OFONO_REGISTRATION_SECONDS:-} ]]; then
    [[ $MARBLE_OFONO_REGISTRATION_SECONDS =~ ^[0-9]+$ &&
        $MARBLE_OFONO_REGISTRATION_SECONDS -ge 32 && $MARBLE_OFONO_REGISTRATION_SECONDS -le 90 ]]
    printf '%s\n' "$MARBLE_OFONO_REGISTRATION_SECONDS" > "$pack/ofono-registration-seconds"
    entries+=(ofono-registration-seconds)
fi
python3 - "$pack" <<'PY'
from pathlib import Path
import hashlib
import sys
root = Path(sys.argv[1])
with (root / "CHECKSUMS").open("w") as manifest:
    for path in sorted(root.rglob("*")):
        if path == root / "CHECKSUMS":
            continue
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as src:
                sha = hashlib.file_digest(src, "sha256").hexdigest()
            manifest.write(f"{sha}  {path.relative_to(root)}\n")
        elif not path.is_dir() or path.is_symlink():
            raise SystemExit(f"Unexpected staging path {path.relative_to(root)}")
PY
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -czf "$pack/upload.tgz" -C "$pack" "${entries[@]}"
sha=$(shasum -a 256 "$pack/upload.tgz" | cut -d ' ' -f1)
read -r -d '' bootstrap <<'PHONE' || :
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
[ "$(cat /marble-net/mainline-identity)" = "$3 physical marble" ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
exec 9>/run/marble-halium-modem.lock
if ! flock -n 9; then
    printf '%s\n' 'marble_halium_modem=blocked|reason=probe-already-running'
    exit 1
fi
work=$(mktemp -d /run/marble-halium-modem.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
cat > transfer.tgz
printf '%s  %s\n' "$2" transfer.tgz | sha256sum -c -
printf 'marble_modem_transfer=verified|bytes=%s\n' "$(stat -c %s transfer.tgz)"
tar -xzf transfer.tgz
rm -f transfer.tgz
printf '%s\n' 'marble_modem_firmware_extract=ready|storage=ram'
sha256sum -c CHECKSUMS >/dev/null
printf '%s\n' 'marble_modem_artifacts=matched'
[ "$(cat run-id)" = "$3" ]
if [ "$3" != 7b02612010000053 ]; then
    zcat /proc/config.gz | grep -qx 'CONFIG_XFRM_USER=y'
    printf '%s\n' 'marble_netlink_xfrm=ready'
fi
if [ "$3" = 7b02612010000054 ]; then
    zcat /proc/config.gz | grep -qx 'CONFIG_RMNET=y'
    printf '%s\n' 'marble_rmnet_config=ready'
fi
sh ./phone.sh "$1"
PHONE
quoted=$(python3 -c 'import shlex,sys; print(shlex.quote(sys.argv[1]))' "$bootstrap")
"${transport[@]}" "sh -c $quoted pilot-modem '$boot' '$sha' '$run_id'" < "$pack/upload.tgz"
