#!/bin/sh
# Only the dedicated temporary root may use this branch. Validate both target
# requests, including the one for home. A second mount there is forbidden.
marble_trial_layout() (
    set -eu
    [ "$#" = 2 ] || exit 31
    case "$1:$2" in /:root|/home:home) ;; *)exit 32;;esac
    for p in /home /etc /run /run/marble-trial;do
        [ -d "$p" ] && [ ! -L "$p" ] && [ "$(readlink -f "$p")" = "$p" ] ||exit 33
    done
    [ "$(stat -c %d /)" = "$(stat -c %d /home)" ] ||exit 34
    # Refuse bind aliases of the root, other lower trees, extra home mounts
    # (even on the same filesystem), exposed volumes and replacement layers.
    awk -v target=/ -f /usr/libexec/marble-official/trial-mounts.awk /proc/self/mountinfo ||exit 35
    [ "$(stat -c %u:%g:%a /run/marble-trial)" = 0:0:700 ] ||exit 36
    for x in /run/marble-trial/source/marble-trial9 /run/marble-trial/memory/upper /run/marble-protection-failed;do
        [ ! -L "$x" ] && [ ! -e "$x" ] ||exit 37
    done
    for f in /etc/marble-trial9 /etc/fstab /run/marble-trial/selected /run/marble-hardware \
        /etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf;do
        [ -f "$f" ] && [ ! -L "$f" ] && [ "$(readlink -f "$f")" = "$f" ] && [ "$(stat -c %u:%g:%h "$f")" = 0:0:1 ] ||exit 38
    done
    [ ! -s /run/marble-hardware ] ||exit 39
    sha256sum -c - >/dev/null <<'CONTROL' ||exit 40
fe6299a497000a47fd1e5fcf92cf87f9b621be690d5272f1e6214ceb764da7de  /etc/marble-trial9
76b249e507ad9793bfabc7f110b40bd7a9761c81f1af86f7d6e31f79959ca3f4  /etc/fstab
51dd6220a80d5a2968169d583e533a6b2bc60cc65d8bb416eaf1213629857179  /etc/systemd/system/marble-ab-mark-successful.service.d/99-offline-trial.conf
SELECTED_HASH  /run/marble-trial/selected
MOUNTS_HASH  /usr/libexec/marble-official/trial-mounts.awk
CONTROL
)
marble_trial_system() (
    # The mount contract alone cannot establish where the lower tree came
    # from. Check the actual boot and all three live write-protection flags.
    [ "$(uname -r)" = 7.2.8-marble-hadk2 ] ||exit 41
    tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble ||exit 42
    sha256sum -c - >/dev/null <<'IDENTITY' ||exit 43
1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed  /proc/cmdline
8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e  /proc/device-tree/chosen/bootargs
IDENTITY
    [ -f /run/marble-trial/storage-boot ] && [ ! -L /run/marble-trial/storage-boot ] ||exit 44
    [ "$(stat -c %u:%g:%a:%h /run/marble-trial/storage-boot)" = 0:0:600:1 ] ||exit 44
    cmp /proc/sys/kernel/random/boot_id /run/marble-trial/storage-boot >/dev/null ||exit 44
    tool=/usr/libexec/marble-official/busybox
    for path in /dev/sda33 /dev/mapper/sailfish-root /dev/mapper/sailfish-home;do
        [ -b "$path" ] && [ "$("$tool" blockdev --getro "$path")" = 1 ] ||exit 45
        dev=$(stat -Lc %t:%T "$path") ||exit 46
        id=$(printf '%d:%d' "0x${dev%:*}" "0x${dev#*:}") ||exit 46
        awk -v d="$id" '$3==d{seen++} END{exit (seen>0)}' /proc/self/mountinfo ||exit 46
    done
)
