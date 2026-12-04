#!/android/marble-initrd/busybox sh
set -eu

bb() { /android/marble-initrd/busybox "$@"; }
iface=$1
run_id=$2
mode=${3:-ecm}
case "$iface" in
    ''|*[!a-zA-Z0-9_]*) exit 35 ;;
esac

work=/marble-net
bb mkdir -p "$work/www"
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
. /etc/sailfish-release
if [ "$mode" = netkeep ]; then
    printf 'marble_native_ecm=starting|id=%s|boot_id=%s\n' "$run_id" "$boot_id" > "$work/www/status"
else
    printf 'marble_usb_ecm=ready|id=%s|release=%s|boot_id=%s\n' \
        "$run_id" "$VERSION_ID" "$boot_id" > "$work/www/status"
fi
bb cat > "$work/udhcpd.conf" <<EOF
interface $iface
start 192.168.231.2
end 192.168.231.2
option subnet 255.255.255.252
option lease 30
lease_file $work/leases
pidfile $work/udhcpd.pid
EOF

bb ip addr add 192.168.231.1/30 dev "$iface"
bb ip link set "$iface" up
dhcp=
http=
cleanup()
{
    for pid in "$http" "$dhcp"; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
    bb ip link set "$iface" down || :
}
trap cleanup EXIT
trap 'exit 35' INT TERM

bb udhcpd -f "$work/udhcpd.conf" &
dhcp=$!
bb httpd -f -p 192.168.231.1:8080 -h "$work/www" &
http=$!
if [ "$mode" = netkeep ]; then
    kill -0 "$http" "$dhcp" || exit 35
    printf '%s\n' "$http" > "$work/httpd.pid"
    (
        elapsed=0
        while [ "$elapsed" -lt 90 ]; do
            bb dmesg | bb tail -n 160 > "$work/kernel.new"
            bb mv "$work/kernel.new" "$work/www/kernel.log"
            bb sleep 1
            elapsed=$((elapsed + 1))
        done
    ) </dev/null > "$work/log-collector.log" 2>&1 &
    trap - EXIT
    exit 0
fi
bb sleep 20
kill -0 "$http" "$dhcp" || exit 35
