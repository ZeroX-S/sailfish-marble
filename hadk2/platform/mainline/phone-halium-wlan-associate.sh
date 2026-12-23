#!/bin/sh
set -eu
umask 077

bb=/marble-net/.watchdog/busybox
bundle=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
managed=${MARBLE_WIFI_MANAGED:-no}
stop_file=${MARBLE_WIFI_RUNTIME:-$bundle}/stop
stopping() { [ "$managed" = yes ] && [ -f "$stop_file" ]; }
android() { "$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- "$@" </dev/null; }
fail()
{
    printf 'marble_vendor_wifi_association=blocked|reason=%s\n' "$1"
    exit 1
}
[ "$(cat /marble-net/mainline-identity)" = "$MARBLE_WIFI_EXPECTED_RUN physical marble" ]
[ "$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)" = "/dev/loop0 ext4" ]
[ -s /marble-net/sidecar-root ]
[ "$(findmnt -nr -o FSTYPE --target /run/marble-halium/root/data)" = tmpfs ]
[ -f /marble-net/session-kept ]
device=/dev/disk/by-partlabel/userdata
[ -b "$device" ]
userdata=$(cat /marble-net/sidecar-userdata)
[ "$(readlink -f "$device")" = "/dev/$userdata" ]
[ "$(blkid -p -s TYPE -o value "$device")" = ext4 ]
command -v debugfs >/dev/null
scratch=$(mktemp -d /run/marble-wifi-v9.XXXXXX)
profile_directory=/home/defaultuser/.local/share/system/privileged/connman
uplink=marble-halium-wlan-uplink.service
uplink_started=no
guest_dir=
started=no
global=
init_pid=
cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    if [ "$uplink_started" = yes ]; then systemctl stop "$uplink" || result=1; fi
    if [ "$started" = yes ]; then
        if [ -n "$global" ]; then
            android /vendor/bin/wpa_cli -g "$global" raw IFNAME=wlan0 DISCONNECT >/dev/null 2>&1 || :
        fi
        android /system/bin/setprop ctl.stop wpa_supplicant || result=1
        for _ in 1 2 3 4; do
            [ "$(android /system/bin/getprop init.svc.wpa_supplicant || :)" = stopped ] && break
            sleep 1
        done
        [ "$(android /system/bin/getprop init.svc.wpa_supplicant)" = stopped ] || result=1
    fi
    if [ -n "$guest_dir" ]; then
        android /system/bin/toybox rm -rf "$guest_dir" || result=1
    fi
    rm -rf -- "$scratch"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if stopping; then exit 0; fi
# Read the authorized V9 profiles from the device. The backing filesystem
# stays mounted by the sidecar, so debugfs reads metadata without its bitmaps.
debugfs -c -R "ls -p $profile_directory" "$device" 2>/dev/null |
    awk -F / '$3 ~ /^04/ && $6 ~ /^wifi_[[:xdigit:]_]+_managed_psk$/ {print $6}' > "$scratch/profiles"
printf 'update_config=0\nap_scan=1\np2p_disabled=1\n' > "$scratch/saved.conf"
count=0
while IFS= read -r profile; do
    debugfs -c -R "cat $profile_directory/$profile/settings" "$device" > "$scratch/profile" 2>/dev/null
    if "$bundle/v9-wifi-profile" "$scratch/profile" >> "$scratch/saved.conf"; then
        count=$((count + 1))
    fi
    rm -f -- "$scratch/profile"
done < "$scratch/profiles"
[ "$count" -gt 0 ] || fail no-eligible-saved-profile
printf 'marble_v9_wifi_profiles=available|scope=phone-memory-only|count=%s\n' "$count"
sed -n 's/^[[:space:]]*ssid=//p' "$scratch/saved.conf" | tr 'A-F' 'a-f' > "$scratch/ssids"

init_pid=$(lxc-info -n android -pH)
nsenter -t "$init_pid" -n ip -o link show dev wlan0 |
    awk -F '[<>]' '{print "marble_vendor_wifi_link_flags=" $2}'
if [ "$managed" = no ] && "$bundle/run-wificond-scan.sh"; then
    matched=$(nsenter -t "$init_pid" -n iw dev wlan0 scan dump |
        awk '/^[[:space:]]+SSID: / {sub(/^[[:space:]]+SSID: /, ""); print}' |
        while IFS= read -r name; do
            encoded=$(printf '%s' "$name" | od -An -tx1 | tr -d ' \n')
            if grep -Fxq "$encoded" "$scratch/ssids"; then printf '1\n'; fi
        done | wc -l | tr -d ' ')
    printf 'marble_v9_wifi_visible_matches=%s\n' "$matched"
fi

android /system/bin/sh -c '
    mkdir -p /data/vendor/wifi/wpa/sockets
    chown 1010:1010 /data/vendor/wifi /data/vendor/wifi/wpa /data/vendor/wifi/wpa/sockets
    chmod 0770 /data/vendor/wifi /data/vendor/wifi/wpa /data/vendor/wifi/wpa/sockets
'
guest_dir=$(android /system/bin/toybox mktemp -d /data/vendor/wifi/wpa/marble-saved.XXXXXX)
case "$guest_dir" in /data/vendor/wifi/wpa/marble-saved.??????) ;; *) fail guest-config-path ;; esac
"$bb" timeout -k 2 6 lxc-attach -n android --clear-env -- /system/bin/sh -c '
    umask 077
    cat > "$1/saved.conf"
    chown -R 1010:1010 "$1"
' sh "$guest_dir" < "$scratch/saved.conf"
rm -f "$scratch/saved.conf"
case "$(android /system/bin/getprop init.svc.wpa_supplicant)" in
    ''|stopped) ;;
    *) fail supplicant-in-use ;;
esac
android /system/bin/setprop ctl.start wpa_supplicant
started=yes
for _ in 1 2 3 4 5; do
    [ "$(android /system/bin/getprop init.svc.wpa_supplicant)" = running ] && break
    sleep 1
done
[ "$(android /system/bin/getprop init.svc.wpa_supplicant)" = running ] || fail vendor-supplicant-start
for _ in $(seq 1 10); do
    if android /system/bin/lshal list -i 2>/dev/null |
        grep -Eq '^android.hardware.wifi.supplicant@1\.[0-4]::ISupplicant/default$'; then break; fi
    sleep 1
done
android /system/bin/lshal list -i 2>/dev/null |
    grep -E '^android.hardware.wifi.supplicant@1\.[0-4]::ISupplicant/default$' || fail vendor-supplicant-hidl
global=
for socket in /dev/socket/wpa_wlan0 /dev/socket/vendor_wpa_wlan0; do
    if android /vendor/bin/wpa_cli -g "$socket" ping 2>/dev/null | grep -Fxq PONG; then
        global=$socket
        break
    fi
done
[ -n "$global" ] || fail vendor-supplicant-control-socket
printf 'marble_vendor_supplicant=ready|scope=stock-hidl-and-control\n'
android /vendor/bin/wpa_cli -g "$global" interface_add wlan0 "$guest_dir/saved.conf" nl80211 \
    /data/vendor/wifi/wpa/sockets 2>/dev/null | grep -Fxq OK || fail vendor-supplicant-interface

wpa()
{
    android /vendor/bin/wpa_cli -g "$global" raw IFNAME=wlan0 "$@"
}
wpa PING | grep -Fxq PONG || fail vendor-supplicant-local-interface
loaded=$(wpa LIST_NETWORKS | awk -F '\t' '$1 ~ /^[0-9]+$/ {n++} END{print n+0}')
printf 'marble_vendor_supplicant_networks|loaded=%s\n' "$loaded"
[ "$loaded" -gt 0 ] || fail vendor-supplicant-config-not-loaded
wpa ENABLE_NETWORK all | grep -Fxq OK || fail enable-saved-networks
wpa SCAN | awk '/^(OK|FAIL|FAIL-BUSY)$/ {print "marble_vendor_supplicant_scan_request=" $0}'
first_network=$(wpa LIST_NETWORKS | awk -F '\t' '$1 ~ /^[0-9]+$/ {print $1; exit}')
[ -n "$first_network" ]
wpa SELECT_NETWORK "$first_network" | grep -Fxq OK || fail select-saved-network
wpa REASSOCIATE | awk '/^(OK|FAIL)$/ {print "marble_vendor_supplicant_reassociate=" $0}'
previous=
for attempt in $(seq 1 22); do
    if stopping; then exit 0; fi
    if [ "$attempt" = 11 ] && [ "$loaded" -gt 1 ]; then
        second_network=$(wpa LIST_NETWORKS | awk -F '\t' -v first="$first_network" '$1 ~ /^[0-9]+$/ && $1 != first {print $1; exit}')
        if [ -n "$second_network" ]; then
            wpa SELECT_NETWORK "$second_network" | grep -Fxq OK || fail select-second-saved-network
        fi
    fi
    state=$(wpa STATUS 2>/dev/null | sed -n 's/^wpa_state=\([A-Z0-9_]*\)$/\1/p' || :)
    if [ -n "$state" ] && [ "$state" != "$previous" ]; then
        printf 'marble_vendor_supplicant_state=%s\n' "$state"
        previous=$state
    fi
    if [ "$state" = COMPLETED ]; then
        init_pid=$(lxc-info -n android -pH)
        nsenter -t "$init_pid" -n iw dev wlan0 link | grep -q '^Connected to ' || fail no-physical-association
        printf 'marble_vendor_wifi_association=ready|scope=stock-supplicant-v9-saved-profile|iface=wlan0\n'
        systemctl start "$uplink"
        uplink_started=yes
        for _ in $(seq 1 35); do
            if stopping; then exit 0; fi
            if ip -4 address show dev halium0 2>/dev/null | grep -Fq 'inet 10.255.251.2/30'; then break; fi
            sleep 1
        done
        ip -4 address show dev halium0 | grep -F 'inet 10.255.251.2/30'
        if [ "$managed" = yes ]; then
            printf 'marble_sidecar_wlan_station=ready|mode=managed|scope=vendor-hal-egress\n'
            systemd-notify --pid="$MARBLE_WIFI_MAIN_PID" --ready
            while ! stopping; do
                systemctl is-active --quiet "$uplink" || fail uplink-stopped
                sleep 2
            done
            exit 0
        fi
        [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ] || fail management-usb
        answer=$(getent ahostsv4 example.com | awk '!seen {print $1; seen=1}')
        [ -n "$answer" ] || fail sailfish-dns
        ip -4 route get "$answer" | grep -E 'dev halium0.*src 10\.255\.251\.2' || fail sailfish-egress
        gdbus call --system --timeout 4 --dest net.connman --object-path / \
            --method net.connman.Clock.GetProperties || :
        time_before=$(date -u +%s)
        for _ in $(seq 1 30); do
            time_after=$(date -u +%s)
            [ "$time_after" -lt "$((time_before + 120))" ] || break
            sleep 1
        done
        printf 'marble_wlan_clock_sample|before=%s|after=%s\n' "$time_before" "$time_after"
        if result=$(curl -q --noproxy '*' -4 --interface halium0 --connect-timeout 6 --max-time 14 \
            --silent --show-error --proto '=https' -o "$scratch/http" -w '%{http_code}' https://example.com/ 2> "$scratch/curl-error") && [ "$result" = 200 ]; then
            transport=https
        else
            result=$(curl -q --noproxy '*' -4 --interface halium0 --connect-timeout 6 --max-time 14 \
                --silent --show-error --proto '=http' -o "$scratch/http" -w '%{http_code}' http://example.com/) || fail sailfish-http
            [ "$result" = 200 ] || fail sailfish-http-status
            transport=http
            cat "$scratch/curl-error" >&2
        fi
        [ -s "$scratch/http" ] && [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
        printf 'marble_r35_sailfish_wlan=ready|scope=vendor-hal-egress|transport=%s|http_status=%s|bytes=%s\n' \
            "$transport" "$result" "$(wc -c < "$scratch/http" | tr -d ' ')"
        exit 0
    fi
    sleep 1
done
fail association-timeout
