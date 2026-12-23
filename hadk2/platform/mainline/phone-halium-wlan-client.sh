#!/bin/sh
# Acquire and renew the IPv4 lease in the stock Halium WLAN namespace.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_halium_wlan_client=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 1 ] || exit 2
event=$1
case "$event" in run|fixture-run|stop|bound|renew|deconfig|nak|leasefail) ;; *) exit 2 ;; esac
state=/run/marble-halium-wlan-client
bridge_state=/run/marble-halium-wlan-uplink
bridge=/usr/libexec/marble-halium-wlan-uplink
assets=/var/lib/marble-halium/wlan/assets
MARBLE_NFT_BIN=$assets/tools/nft
export MARBLE_NFT_BIN
bb=/marble-net/.watchdog/busybox

[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ -f /run/marble-halium-dedicated-kernel ] ||
    fail dedicated-kernel
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail runtime-filesystem
boot=$(cat /proc/sys/kernel/random/boot_id)
read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
case "$profile:$board:$event" in
    physical:marble:fixture-run|qemu-virtio:other:run) fail boot-profile ;;
    physical:marble:*) device=wlan0; attach=attach ;;
    qemu-virtio:other:*) device=wan0; attach=fixture-attach ;;
    *) fail boot-profile ;;
esac

in_android() { nsenter -t "$pid" -n -- "$@"; }
ifindex()
{
    in_android ip -o link show dev "$device" | awk -F: '{print $1}'
}

if [ "$event" = run ] || [ "$event" = fixture-run ]; then
    [ -x "$bridge" ] || fail missing-uplink-program
    pid=$(lxc-info -n android -pH)
    case "$pid" in ''|*[!0-9]*) fail android-pid ;; esac
    [ "$pid" -gt 1 ] || fail android-pid
    netns=$(readlink "/proc/$pid/ns/net") || fail android-namespace
    [ "$netns" != "$(readlink /proc/1/ns/net)" ] || fail android-namespace
    index=$(ifindex)
    [ -n "$index" ] || fail missing-interface
    if [ "$profile" = physical ]; then
        in_android iw dev "$device" link | grep -q '^Connected to ' || fail missing-vendor-association
    fi
    [ -z "$(in_android ip -o -4 address show dev "$device" scope global)" ] &&
        [ -z "$(in_android ip -4 route show default dev "$device")" ] || fail existing-ipv4-lease
    [ ! -e "$bridge_state" ] || fail existing-uplink
    (cd "$assets" && sha256sum -c /usr/share/marble-halium/wlan-assets.sha256 >/dev/null) ||
        fail asset-digest
    for module in veth nf_tables nf_nat nft_chain_nat nft_masq nft_ct; do
        [ -d "/sys/module/$module" ] ||
            "$bb" timeout -k 1 8 "$bb" insmod "$assets/kernel/$module.ko" || fail "module-$module"
    done
    mkdir -m 0700 "$state" || fail existing-client-state
    printf '%s %s %s %s\n' "$boot" "$pid" "$netns" "$index" > "$state/identity"
    exec nsenter -t "$pid" -n -- "$bb" udhcpc -f -R -i "$device" -p "$state/pid" -t 3 -T 3 -A 5 -s "$0"
fi

if [ "$event" = stop ] && [ ! -e "$state" ]; then exit 0; fi
exec 9>/run/marble-halium-wlan-client.lock
flock -w 3 9 || fail client-operation-in-flight
read -r previous_boot pid netns index < "$state/identity" || fail client-identity
[ "$previous_boot" = "$boot" ] || fail client-identity
same_interface()
{
    [ "$(readlink "/proc/$pid/ns/net" 2>/dev/null || :)" = "$netns" ] &&
        [ "$(ifindex 2>/dev/null)" = "$index" ]
}

clear_lease()
{
    if [ -f "$state/bridge" ]; then
        nsenter -t 1 -n -- "$bridge" detach "$boot" 9>&- || fail release-uplink
        rm -f -- "$state/bridge"
    fi
    if same_interface; then
        if [ -s "$state/gateway" ]; then
            read -r gateway < "$state/gateway"
            if in_android ip -4 route show default dev "$device" proto static |
                awk -v gateway="$gateway" '$2 == "via" && $3 == gateway && / metric 127( |$)/ {found = 1} END {exit !found}'; then
                in_android ip -4 route del default via "$gateway" dev "$device" proto static metric 127 ||
                    fail release-gateway
            fi
        fi
        if [ -s "$state/address" ]; then
            read -r address < "$state/address"
            if in_android ip -o -4 address show dev "$device" |
                awk -v address="$address" '$3 == "inet" && $4 == address {found = 1} END {exit !found}'; then
                in_android ip -4 address del "$address" dev "$device" || fail release-address
            fi
        fi
    fi
    rm -f -- "$state/gateway" "$state/address" "$state/lease"
}

if [ "$event" = stop ]; then
    clear_lease
    rm -f -- "$state/identity" "$state/pid"
    rmdir -- "$state"
    printf 'marble_halium_wlan_client=stopped|boot_id=%s\n' "$boot"
    exit 0
fi

if [ "${interface:-}" != "$device" ] || [ "$(readlink /proc/self/ns/net)" != "$netns" ] ||
    ! same_interface; then
    fail lease-interface
fi
case "$event" in
    deconfig|nak|leasefail)
        clear_lease
        printf 'marble_halium_wlan_client=unconfigured|event=%s|boot_id=%s\n' "$event" "$boot"
        exit 0 ;;
esac

if ! lease=$(printf '%s\n' "${ip:-}" "${subnet:-}" "${router:-}" "${dns:-}" | awk '
    function unicast(s, octet, i) {
        if (split(s, octet, ".") != 4 || octet[1] == 0 || octet[1] == 127 || octet[1] > 223) return 0
        for (i = 1; i <= 4; i++)
            if (octet[i] !~ /^(0|[1-9][0-9]?[0-9]?)$/ || octet[i] > 255) return 0
        return 1
    }
    BEGIN {
        bits[255] = 8; bits[254] = 7; bits[252] = 6; bits[248] = 5; bits[240] = 4
        bits[224] = 3; bits[192] = 2; bits[128] = 1; bits[0] = 0
    }
    NR == 1 { address = $0 }
    NR == 2 {
        if (split($0, mask, ".") != 4) exit 1
        for (i = 1; i <= 4; i++) {
            if (!(mask[i] in bits) || (partial && mask[i] != 0)) exit 1
            prefix += bits[mask[i]]
            partial = bits[mask[i]] < 8
        }
    }
    NR == 3 { gateway = $1 }
    NR == 4 { resolver = $1 }
    END {
        if (!prefix || !unicast(address) || !unicast(gateway) || !unicast(resolver)) exit 1
        print address "/" prefix, gateway, resolver
    }
'); then
    clear_lease
    fail invalid-ipv4-lease
fi
if [ -s "$state/lease" ] && [ "$(cat "$state/lease")" = "$lease" ]; then
    printf 'marble_halium_wlan_client=ready|event=%s|changed=no|boot_id=%s\n' "$event" "$boot"
    exit 0
fi

clear_lease
trap 'clear_lease' EXIT
trap 'exit 1' HUP INT TERM
read -r address gateway resolver <<EOF
$lease
EOF
in_android ip -4 address add "$address" dev "$device" || fail configure-address
printf '%s\n' "$address" > "$state/address"
in_android ip -4 route add default via "$gateway" dev "$device" proto static metric 127 || fail configure-gateway
printf '%s\n' "$gateway" > "$state/gateway"
[ ! -e "$bridge_state" ] || fail existing-uplink
nsenter -t 1 -n -- "$bridge" "$attach" "$boot" "$resolver" 9>&- || fail configure-uplink
touch "$state/bridge"
printf '%s\n' "$lease" > "$state/lease"
trap - EXIT HUP INT TERM
printf 'marble_halium_wlan_client=ready|event=%s|changed=yes|boot_id=%s\n' "$event" "$boot"
