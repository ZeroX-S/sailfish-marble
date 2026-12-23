#!/bin/sh
# Export the connected Halium WLAN to Sailfish as a private Ethernet uplink.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_halium_wlan_uplink=blocked|reason=%s\n' "$1" >&2
    exit 1
}

if [ "$#" = 1 ] && [ "$1" = detach-current-boot ]; then
    set -- detach "$(cat /proc/sys/kernel/random/boot_id)"
fi
case "$#:${1:-}" in
    3:attach|3:fixture-attach|2:detach) ;;
    *) printf 'Usage: %s {attach|fixture-attach} BOOT_ID IPV4_DNS | detach BOOT_ID\n' "$0" >&2; exit 2 ;;
esac
mode=$1
boot=$2
[ "$(id -u)" = 0 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] ||
    fail boot-identity
read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
case "$mode:$profile:$board" in
    attach:physical:marble|detach:physical:marble) uplink=wlan0 ;;
    fixture-attach:qemu-virtio:other|detach:qemu-virtio:other) uplink=wan0 ;;
    *) fail boot-profile ;;
esac
[ -f /run/marble-halium-dedicated-kernel ] || fail dedicated-kernel
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) ;;
    ext4)
        [ -s /marble-net/sidecar-root ] || fail isolated-root
        case "$(findmnt -nr -o SOURCE --target /)" in /dev/loop[0-9]*) ;; *) fail isolated-root ;; esac
        ;;
    *) fail isolated-root ;;
esac
state=/run/marble-halium-wlan-uplink
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail runtime-filesystem
bb=/marble-net/.watchdog/busybox
nft=${MARBLE_NFT_BIN:-/usr/sbin/nft}
[ -x "$nft" ] || fail missing-nft
host=halium0
peer=halium-peer0
gateway=10.255.251.1
client=10.255.251.2
subnet=10.255.251.0/30
namespace()
{
    nsenter -t "$pid" -n -- "$@"
}

exec 9>/run/marble-halium-wlan-uplink.lock
flock -n 9 || fail uplink-operation-in-flight

release()
{
    result=0
    if [ -f "$state/dhcp-pid" ]; then
        read -r server < "$state/dhcp-pid"
        if [ -r "/proc/$server/cmdline" ] &&
            [ "$(readlink "/proc/$server/ns/net" 2>/dev/null || :)" = "$netns" ] &&
            tr '\000' ' ' < "/proc/$server/cmdline" | grep -Fq "udhcpd -f $state/udhcpd.conf "; then
            kill "$server" || result=1
        fi
    fi
    if [ "$(readlink "/proc/$pid/ns/net" 2>/dev/null || :)" = "$netns" ]; then
        if [ -f "$state/firewall" ]; then
            namespace "$nft" delete table ip marble_halium_uplink &&
                rm -f -- "$state/firewall" || result=1
        fi
        if [ "$forward" = 0 ] && [ -f "$state/forward-enabled" ]; then
            namespace sysctl -qw net.ipv4.ip_forward=0 &&
                rm -f -- "$state/forward-enabled" || result=1
        fi
    fi
    if [ -f "$state/ifindex" ] && [ -r "/sys/class/net/$host/ifindex" ]; then
        [ "$(cat "/sys/class/net/$host/ifindex")" = "$(cat "$state/ifindex")" ] ||
            fail changed-host-interface
        ip link delete dev "$host" || result=1
    fi
    [ "$result" = 0 ] || fail uplink-release
    rm -rf -- "$state"
}

if [ "$mode" = detach ]; then
    [ -f "$state/identity" ] || exit 0
    read -r previous_boot pid netns forward < "$state/identity" || fail runtime-identity
    [ "$previous_boot" = "$boot" ] || fail runtime-identity
    release
    printf 'marble_halium_wlan_uplink=stopped|boot_id=%s\n' "$boot"
    exit 0
fi

dns=$3
case "$dns" in ''|*[!0-9.]*) fail invalid-ipv4-dns ;; esac
printf '%s\n' "$dns" | awk -F. '
    { valid = NF == 4
      for (i = 1; i <= NF; i++)
          if ($i !~ /^[0-9]+$/ || $i > 255 || length($i) > 3) valid = 0 }
    END { exit !valid }
' || fail invalid-ipv4-dns
pid=$(lxc-info -n android -pH)
case "$pid" in ''|*[!0-9]*) fail android-session ;; esac
[ "$pid" -gt 1 ] || fail android-session
netns=$(readlink "/proc/$pid/ns/net") || fail android-network-namespace
[ "$netns" != "$(readlink /proc/self/ns/net)" ] || fail android-network-namespace
if [ "$mode" = attach ]; then
    namespace iw dev "$uplink" link | grep -q '^Connected to ' || fail missing-vendor-association
fi
namespace ip -4 route show default dev "$uplink" | grep -q '^default via ' ||
    fail missing-uplink-route
if ip link show dev "$host" >/dev/null 2>&1 || namespace ip link show dev "$peer" >/dev/null 2>&1 ||
    namespace "$nft" list table ip marble_halium_uplink >/dev/null 2>&1; then
    fail existing-uplink-resources
fi
for ns in host android; do
    if [ "$ns" = android ]; then
        routes=$(namespace ip -4 route show match "$subnet")
    else
        routes=$(ip -4 route show match "$subnet")
    fi
    if printf '%s\n' "$routes" | grep -Ev '^(default|$)' | grep -q .; then
        fail uplink-subnet-in-use
    fi
done
forward=$(namespace cat /proc/sys/net/ipv4/ip_forward)
case "$forward" in 0|1) ;; *) fail forwarding-state ;; esac

mkdir -m 0700 "$state" || fail existing-uplink-state
cleanup()
{
    rc=$?
    trap - EXIT
    if [ "$rc" != 0 ]; then release; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf '%s %s %s %s\n' "$boot" "$pid" "$netns" "$forward" > "$state/identity"
ip link add "$host" type veth peer name "$peer" netns "$pid"
cat "/sys/class/net/$host/ifindex" > "$state/ifindex"
namespace ip -4 address add "$gateway/30" dev "$peer"
namespace "$nft" -f - <<NFT
create table ip marble_halium_uplink
table ip marble_halium_uplink {
    chain local_dhcp {
        type filter hook input priority filter; policy accept;
        iifname "$peer" udp dport 67 accept
        iifname "$peer" drop
    }
    chain forward_uplink {
        type filter hook forward priority filter; policy accept;
        iifname "$peer" oifname "$uplink" ip saddr $client accept
        iifname "$uplink" oifname "$peer" ip daddr $client ct state established,related accept
        iifname "$peer" drop
        oifname "$peer" drop
    }
    chain translate {
        type nat hook postrouting priority srcnat; policy accept;
        oifname "$uplink" ip saddr $client masquerade
    }
}
NFT
touch "$state/firewall"
if [ "$forward" = 0 ]; then
    touch "$state/forward-enabled"
    namespace sysctl -qw net.ipv4.ip_forward=1
fi
cat > "$state/udhcpd.conf" <<CONF
start $client
end $client
max_leases 1
interface $peer
lease_file $state/leases
pidfile $state/udhcpd-native.pid
option subnet 255.255.255.252
option router $gateway
option dns $dns
option lease 300
CONF
: > "$state/leases"
namespace ip link set dev "$peer" up
nsenter -t "$pid" -n -- "$bb" udhcpd -f "$state/udhcpd.conf" 9>&- </dev/null >"$state/dhcp.log" 2>&1 &
server=$!
printf '%s\n' "$server" > "$state/dhcp-pid"
ip link set dev "$host" up
sleep 1
kill -0 "$server" 2>/dev/null || fail dhcp-server
printf 'marble_halium_wlan_uplink=ready|boot_id=%s|interface=%s|dhcp=available\n' "$boot" "$host"
