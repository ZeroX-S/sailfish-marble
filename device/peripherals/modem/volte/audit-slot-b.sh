#!/bin/sh
# Read the extracted Slot-B OTA and signed Sailfish fixture. Write scratch in cwd.
set -eu
LC_ALL=C
export LC_ALL
ota=${1:?pass extracted Slot-B OTA directory}
sf=${2:?pass extracted signed Sailfish RPM directory}
vendor=$ota/vendor
android=$ota/system/system
scratch=$PWD/volte-elf-audit.$$
mkdir -m 0700 "$scratch"
trap 'rm -rf "$scratch"' 0
trap 'exit 1' HUP INT TERM

needed() {
    readelf -d "$1" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'
}

closure() {
    needed "$1" > "$scratch/next"
    : > "$scratch/seen"
    while [ -s "$scratch/next" ]; do
        mv "$scratch/next" "$scratch/queue"
        : > "$scratch/next"
        while IFS= read -r lib; do
            grep -Fxq "$lib" "$scratch/seen" && continue
            printf '%s\n' "$lib" >> "$scratch/seen"
            found=no
            for dir in "$vendor/lib64" "$vendor/lib64/hw" "$android/lib64/bootstrap" \
                "$android/lib64" "$ota/system_ext/lib64"; do
                if [ -f "$dir/$lib" ]; then
                    needed "$dir/$lib" >> "$scratch/next"
                    found=yes
                    break
                fi
            done
            [ "$found" = yes ] || printf 'missing %s\n' "$lib"
        done < "$scratch/queue"
    done
    printf 'closure_libraries=%s\n' "$(wc -l < "$scratch/seen" | tr -d ' ')"
}

printf '[Sailfish ELF identities]\n'
sha256sum "$sf/usr/lib64/ofono/plugins/binderplugin.so" \
    "$sf/usr/lib64/libofonobinderpluginext.so.1.1.41" \
    "$sf/usr/lib64/libgbinder-radio.so.1.6.7" "$sf/usr/sbin/ofonod"
for lib in "$sf/usr/lib64/ofono/plugins/binderplugin.so" "$sf/usr/lib64/libgbinder-radio.so.1.6.7"; do
    printf '[%s]\n' "${lib##*/}"
    readelf -n "$lib" | grep 'Build ID'
    strings "$lib" | grep -E 'data reg changed|Unexpected getDataRegistrationState|not allowed to attach|setDataAllowed error|^getDataRegistrationState_1_5$|^getDataRegistrationStateResponse_1_5$' || :
done
printf '[binderplugin.so response 173 dispatch]\n'
objdump -d "$sf/usr/lib64/ofono/plugins/binderplugin.so" |
    awk '/cmp[[:space:]]+w1, #0xad([[:space:]]|$)/ {remain=42} remain > 0 {print; remain--}'

printf '[Slot B VINTF]\n'
sed -n '/<manifest version=/,$p' "$vendor/etc/vintf/manifest/vendor.qti.hardware.radio.ims.xml"
sed -n '/<name>vendor.qti.ims.factory<\/name>/,+10p' "$vendor/etc/vintf/manifest_cape.xml"
printf '[Slot B selected properties]\n'
grep -E '^(ro.vendor.use_data_netmgrd|persist.vendor.data.mode|persist.vendor.dpm.vndr\.)' "$vendor/build.prop"
printf '[Slot B direct dependencies and recursive lookup]\n'
for file in bin/hw/qcrilNrd lib64/libqcrilNr.so lib64/libqcrilDataModule.so \
    bin/netmgrd bin/imsdaemon bin/ims_rtp_daemon bin/ipacm bin/qti bin/cnd; do
    printf '[%s]\n' "$file"
    sha256sum "$vendor/$file"
    needed "$vendor/$file" | paste -s -d ' ' -
    closure "$vendor/$file"
done

printf '[Slot B DSI and netmgr boundary]\n'
nm -D "$vendor/lib64/libqcrilDataModule.so" | c++filt | grep -E 'DsiInitCompletedMessage|handleSetInitialAttachApn' | head -9
nm -D "$vendor/lib64/libdsi_netctrl.so" | grep -E 'netmgr_client_(register|send_ping_msg)| dsi_init(_ex)?$'
for file in libqcrilDataModule.so qcrild_libqcrilnr.so; do
    printf '[%s data registration logs]\n' "$file"
    strings "$vendor/lib64/$file" |
        grep -Ei 'getDataRegistrationState(_1_5|Response| cb)|setDataAllowed|dsi.*netmgr|netmgr.*restart' |
        sed '/^_Z/d' | sort -u
done
printf '[Slot B sockets and IMS properties]\n'
for name in bin/netmgrd bin/ipacm bin/qti bin/cnd lib64/lib-imscommon.so \
    lib64/lib-imsdpl.so bin/ims_rtp_daemon; do
    printf '[%s]\n' "$name"
    strings "$vendor/$name" | grep -E '^(/dev/socket/|ims_datad$|vendor.ims\.|persist.vendor.ims\.)' | sort -u
done

printf '[Slot B Android init service lines]\n'
for name in netmgrd imsdaemon ims_rtp_daemon ipacm dataqti cnd; do
    printf '[%s]\n' "$name"
    grep -E '^service |^    (user|group|capabilities|socket|disabled) |^on property:.*(ims|netmgrd|data.mode)' \
        "$vendor/etc/init/$name.rc" || :
done
