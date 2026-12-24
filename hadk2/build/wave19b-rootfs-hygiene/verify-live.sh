#!/bin/sh
set -u
export LC_ALL=C
echo '=== wave19b packages'
for n in adaptation-marble-hadk2-dualboot adaptation-marble-halium-official-std adaptation-marble-halium-fingerprint adaptation-marble-halium-sensors; do
    rpm -q "$n"
    rpm -V "$n"
    printf 'VERIFY_EXIT=%s\n' "$?"
    rpm -V --nomtime "$n"
    printf 'NOMTIME_EXIT=%s\n' "$?"
done
echo '=== stock directories'
stat -c '%a %u:%g %n' / /usr /usr/lib /usr/lib/systemd /usr/lib/systemd/system /usr/libexec /usr/share /usr/share/licenses
echo '=== RPM-owned assets'
for path in /usr/share/marble-voice /usr/share/marble-voice/routes /usr/share/marble-voice/routes/earpiece.bin /usr/share/marble-voice/routes/headset.bin /usr/share/marble-voice/routes/speaker.bin /usr/share/licenses/marble-fingerprint; do
    stat -c '%a %u:%g %n' "$path"
    rpm -qf "$path"
done
sha256sum /usr/share/marble-voice/routes/*.bin
echo '=== stock RPM verification'
for p in filesystem systemd; do
    echo "=== $p"
    rpm -V "$p"
    printf 'VERIFY_EXIT=%s\n' "$?"
done
for spec in uid:user:501 gid:group:20 gid:group:50; do
    label=${spec%%:*}; query=${spec#*:}
    if records=$(find / -xdev -path /home -prune -o "-${query%:*}" "${query#*:}" -exec printf x \;); then
        printf 'ROOT_SCAN|%s|count=%s\n' "$label:${query#*:}" "${#records}"
    else
        printf 'ROOT_SCAN|%s|error\n' "$label:${query#*:}"
    fi
done
if records=$(find / -xdev -path /home -prune -o \( -name '._*' -o -name '.DS_Store' \) -exec printf x \;); then
    printf 'ROOT_SCAN|appledouble_or_ds_store|count=%s\n' "${#records}"
else
    echo 'ROOT_SCAN|appledouble_or_ds_store|error'
fi
/usr/libexec/marble-hadk2-dual/check-rootfs-hygiene
printf 'ROOTFS_GATE_EXIT=%s\n' "$?"
