#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
umask 077
payload=/usr/libexec/marble-official/ims
socket=/dev/socket/ims_datad
backend=/dev/socket/.marble_ims_datad_backend

discover() {
    guest=$(lxc-info -n android -pH 2>/dev/null) || return 1
    case "$guest" in ''|*[!0-9]*) return 1;; esac
    root=/proc/$guest/root
    stage=
    for candidate in "$root"/dev/.marble-qcril-*; do
        [ -d "$candidate" ] && [ ! -L "$candidate" ] &&
            [ -S "$candidate/netmgr/socket/netmgr_connect_socket" ] &&
            [ -S "$candidate/socket/rild0" ] && [ -S "$candidate/socket/rild1" ] &&
            [ -S "$candidate/qmux/ril_ipc" ] && [ -f "$candidate/libminijail.so" ] || continue
        [ -z "$stage" ] || return 1
        stage=$candidate
    done
    [ -n "$stage" ] || return 1
    work=$stage/official-ims
}

socket_unused() {
    awk -v path="$1" '$NF == path {found=1} END {if (found) exit 42}' \
        /proc/net/unix "/proc/$guest/net/unix"
}

cleanup_socket() {
    local socket=$1 id=$work/$2
    if [ -f "$id" ] && [ ! -L "$id" ]; then
        if [ -S "$root$socket" ] &&
            [ "$(stat -c '%d:%i' "$root$socket")" = "$(cat "$id")" ]; then
            # The launcher uses the host network namespace. A bound socket can
            # be in use before listen(), so inspect all UNIX sockets.
            for i in $(seq 1 20); do
                if socket_unused /dev/socket/ims_datad; then break; fi
                sleep .1
            done
            if ! socket_unused /dev/socket/ims_datad || [ "$(stat -c '%d:%i' "$root$socket")" != "$(cat "$id")" ]; then
                echo "marble_official_ims=blocked|reason=ims-socket-in-use" >&2
                return 1
            fi
            rm -- "$root$socket"
        fi
        rm -- "$id"
    fi
}

cleanup() {
    [ -d "$work" ] && [ ! -L "$work" ] || return 0
    cleanup_socket "$socket" socket-id || return 1
    cleanup_socket "$backend" backend-id || return 1
    rm -f -- "$work/launch" "$work/proxy" "$work/imsrtp.policy"
    rmdir -- "$work"
}

if [ "${1:-}" = --cleanup ]; then
    if discover; then cleanup; fi
    exit
fi
[ "$#" = 0 ] || exit 2
for i in $(seq 1 20); do
    if discover; then break; fi
    stage=
    sleep 1
done
[ -n "$stage" ] || { echo "marble_official_ims=blocked|reason=modem-stage" >&2; exit 1; }
cleanup
for path in "$socket" "$backend"; do
    [ ! -e "$root$path" ] && [ ! -L "$root$path" ] ||
        { echo "marble_official_ims=blocked|reason=foreign-ims-socket" >&2; exit 1; }
done
mkdir -m 0700 -- "$work"
install -m 0755 "$payload/run-ims-with-qrtr" "$work/launch"
install -m 0755 "$payload/marble-ims-datad-proxy" "$work/proxy"
"/usr/libexec/marble-hadk2-dual/prod/marble-official/ims/prepare-imsrtp-arm64-policy.sh" "$root/vendor/etc/seccomp_policy/imsrtp.policy" > "$work/imsrtp.policy"
chmod 0644 "$work/imsrtp.policy"
if [ ! -d "$root/data/vendor/imslogs" ]; then
    install -d -m 0770 -o 1001 -g 1001 "$root/data/vendor/imslogs"
fi

guest_stage=${stage#"$root"}
data_pid= rtp_pid= proxy_pid=
stop() {
    trap '' TERM INT
    for pid in "$rtp_pid" "$proxy_pid" "$data_pid"; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
    wait
}
trap stop EXIT
trap 'exit 0' TERM INT
nsenter --target "$guest" --mount --pid --root --wd -- "$guest_stage/official-ims/launch" data "$guest_stage" &
data_pid=$!
for i in $(seq 1 50); do
    kill -0 "$data_pid" || exit 1
    if [ -s "$work/backend-id" ] && awk -v path="$socket" '
        $NF == path && $4 == "00010000" {ready=1} END {exit !ready}' /proc/net/unix; then break; fi
    sleep .1
done
[ "$i" -lt 50 ] || { echo "marble_official_ims=blocked|reason=backend-listener" >&2; exit 1; }
nsenter --target "$guest" --mount --pid --root --wd -- "$guest_stage/official-ims/launch" proxy "$guest_stage" &
proxy_pid=$!
for i in $(seq 1 50); do
    kill -0 "$proxy_pid" || exit 1
    if [ -S "$root$socket" ] && [ -s "$work/socket-id" ]; then break; fi
    sleep .1
done
[ -S "$root$socket" ] && [ -s "$work/socket-id" ]
nsenter --target "$guest" --mount --pid --root --wd -- "$guest_stage/official-ims/launch" rtp "$guest_stage" &
rtp_pid=$!
sleep 1
kill -0 "$data_pid" "$rtp_pid" "$proxy_pid"
systemd-notify --pid="$$" --ready --status="Marble IMS data and RTP processes running"
# Begin Marble passive supervision
if [ -x /usr/libexec/marble-supervise/watcher ]; then
    /usr/libexec/marble-supervise/watcher --parent "$$" --pid "$data_pid" --pid "$rtp_pid" --pid "$proxy_pid" </dev/null &
    marble_monitor_pid=$!
    wait "$marble_monitor_pid" || :
    unset marble_monitor_pid
fi
# End Marble passive supervision
while kill -0 "$data_pid" "$rtp_pid" "$proxy_pid" 2>/dev/null; do sleep 1; done
echo "marble_official_ims=failed|reason=vendor-daemon-exit" >&2
exit 1
