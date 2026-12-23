# Use rtnetlink for link and IPv6 address changes. Start listening *before*
# the first reconciliation. Ownership and cleanup remain with the stock unit.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
monitor=
channel=
close_monitor(){
    exec 3<&-
    if [ -n "$monitor" ];then
        kill "$monitor" 2>/dev/null || :
        wait "$monitor" 2>/dev/null || :
    fi
    if [ -n "$channel" ] && [ -d "$channel" ];then
        rm -f "$channel/input"
        rmdir "$channel"
    fi
}
finish_monitor(){
    rc=$?
    trap - EXIT HUP TERM INT
    close_monitor
    exit "$rc"
}
fallback(){
    # No ExecStopPost during this fallback: retain existing rules until
    # the unchanged standard poller has reconciled the current address set.
    trap - EXIT
    close_monitor
    stock=/usr/libexec/marble-official/ims/ims-ipv6-policy.sh
    echo "3b5a17d5d578319ca2a0aad8a7a1e0b1d96ec0ccf04a8be011c93e383b384464  $stock" |sha256sum -c - >/dev/null ||exit 15
    echo "marble_ims_events=fallback|reason=$1" >&2
    exec /bin/sh "$stock"
}
trap finish_monitor EXIT
trap 'exit 0' TERM INT
trap 'exit 1' HUP
[ "$(stat -c %u:%g:%a .)" = 0:0:700 ] || exit 10
channel=$(mktemp -d ./events.XXXXXXXX) ||fallback scratch
mkfifo -m 600 "$channel/input" ||fallback fifo
# Only the monitor can write into this stream. Remove its directory as soon
# as both ends are open. Closing the reader on exit also releases the writer.
ip -6 -o monitor address link > "$channel/input" &
monitor=$!
exec 3< "$channel/input"
rm "$channel/input"
rmdir "$channel"
channel=
# RTMGRP_LINK | RTMGRP_IPV6_IFADDR. Never assume a spawned monitor is ready.
attempt=0
until awk -v pid="$monitor" '$2==0 && $3==pid && $4=="00000101" {found++} END{exit (found!=1)}' /proc/net/netlink;do
    kill -0 "$monitor" 2>/dev/null ||fallback startup
    attempt=$((attempt+1))
    [ "$attempt" -lt 40 ] || fallback subscription
    sleep .05
done
check_policy(){
    if ! reconcile; then
        echo 'IMS IPv6 policy reconciliation failed' >&2
        exit 1
    fi
}
check_policy
echo 'marble_ims_events=ready|source=netlink|rescan_seconds=60'
while :;do
    # A single fallback scan per minute covers events lost to overrun.
    # No new process on an idle tick. read is a builtin on Sailfish ash.
    if IFS= read -r -t 60 line <&3;then
        # No event or address data is logged. Include link-down and rename:
        # the latter can move an interface out of the rmnet_data* set.
        unset line
        # Collapse bursts without postponing a refresh indefinitely.
        remaining=8
        while [ "$remaining" -gt 0 ] && IFS= read -r -t 0.02 line <&3;do
            remaining=$((remaining-1))
            unset line
        done
    else
        kill -0 "$monitor" 2>/dev/null ||fallback disconnected
        # EOF may race a child exit. A dead socket must not turn into a spin.
        awk -v pid="$monitor" '$2==0 && $3==pid && $4=="00000101" {found++} END{exit (found!=1)}' /proc/net/netlink ||fallback disconnected
    fi
    check_policy
done
