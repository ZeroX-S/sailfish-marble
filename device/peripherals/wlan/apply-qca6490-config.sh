#!/bin/sh
set -eu
bundle=${1:?Pass the marble-native-wlan bundle}
primary=$bundle/firmware/wlan/qca_cld/qca_cld3_qca6490
legacy=$bundle/firmware/qca6490
for dir in "$primary" "$legacy"; do
    ini=$dir/WCNSS_qcom_cfg.ini
    temp=$(mktemp "$dir/.marble-wlan.XXXXXX")
    trap 'rm -f "$temp"' EXIT
    awk '
        /^([[:space:]]*)(gRuntimePM|read_mac_addr_from_mac_file)[[:space:]]*=/ {next}
        !ended && /^[[:space:]]*END[[:space:]]*(#.*)?$/ {
            print "gRuntimePM=0"
            print "read_mac_addr_from_mac_file=1"
            ended=1
        }
        {print}
        END {if (!ended) exit 1}
    ' "$ini" > "$temp"
    chmod 0644 "$temp"
    mv -f "$temp" "$ini"
done
temp=$(mktemp "$primary/.marble-wlan.XXXXXX")
printf '%s\n' 'Intf0MacAddress=027352904B01' END > "$temp"
chmod 0644 "$temp"
mv -f "$temp" "$primary/wlan_mac.bin"
