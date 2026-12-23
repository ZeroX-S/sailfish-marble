#!/bin/sh
# Select the working Android software store for the next Marble sidecar boot.
set -eu
umask 022

[ "$#" = 2 ]
mode=$1
boot=$2
[ "$(id -u)" = 0 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
[ -s /marble-net/sidecar-root ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint / | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'

profile=/etc/marble-halium/codec2-software
dropin_dir=/etc/systemd/system/droid-hal-init.service.d
dropin=$dropin_dir/99-marble-codec2-software.conf
[ ! -L "$profile" ]

case "$mode" in
    --remove)
        rm -f -- "$dropin"
        if [ -d "$profile" ]; then
            rm -f -- "$profile/android.conf" "$profile/vendor.xml" "$profile/vendor-audio.xml" "$profile/start.sh"
            rmdir "$profile"
        fi
        printf 'marble_codec2_profile=ready|mode=stock-next-boot\n'
        ;;
    --install)
        vendor=/run/marble-halium/root/vendor/etc/vintf/manifest
        printf '%s  %s\n' \
            73c9b7c74347884eb8f23feaa2b1ff304f190c6ffbcbb7ce916746d42fff71aa "$vendor/c2_manifest_vendor.xml" \
            298cda5023fc89537f0535743badd03f96cf7e3685465cf549ab052372e66421 "$vendor/c2_manifest_vendor_audio.xml" |
            sha256sum -c -
        install -d -m 0755 "$profile"
        sed '/<instance>default<\/instance>/d; /<instance>dolby<\/instance>/d' \
            "$vendor/c2_manifest_vendor.xml" > "$profile/vendor.xml.new"
        sed '/<hal format="hidl">/,/<\/hal>/d' \
            "$vendor/c2_manifest_vendor_audio.xml" > "$profile/vendor-audio.xml.new"
        grep -q '<instance>software</instance>' "$profile/vendor.xml.new"
        for name in vendor.xml vendor-audio.xml; do mv -f "$profile/$name.new" "$profile/$name"; done
        {
            printf 'lxc.mount.entry = %s vendor/etc/vintf/manifest/c2_manifest_vendor.xml none bind,ro 0 0\n' "$profile/vendor.xml"
            printf 'lxc.mount.entry = %s vendor/etc/vintf/manifest/c2_manifest_vendor_audio.xml none bind,ro 0 0\n' "$profile/vendor-audio.xml"
        } > "$profile/android.conf.new"
        mv -f "$profile/android.conf.new" "$profile/android.conf"
        # Derive the pilot's launcher from the installed Halium launcher.
        # Its binderfs mount and property sockets must stay visible to the host.
        awk -v include="$profile/android.conf" '
            { print }
            $0 == "cp /usr/share/marble-halium/android.conf \"$config\"" {
                found++
                print "printf \"lxc.include = %s\\n\" " include " >> \"$config\""
            }
            END { if (found != 1) exit 1 }
        ' /usr/bin/droid/marble-halium-start.sh > "$profile/start.sh.new"
        sh -n "$profile/start.sh.new"
        chmod 0755 "$profile/start.sh.new"
        mv -f "$profile/start.sh.new" "$profile/start.sh"
        install -d -m 0755 "$dropin_dir"
        {
            printf '[Service]\nExecStart=\n'
            printf 'ExecStart=/bin/sh %s/start.sh\n' "$profile"
        } > "$dropin.new"
        mv -f "$dropin.new" "$dropin"
        printf 'marble_codec2_profile=ready|mode=android-software-next-boot|scope=independent-ufs-root\n'
        ;;
    *) exit 2 ;;
esac
