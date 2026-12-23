#!/bin/sh
# Sourced from the dedicated engineering ramdisk and from its RAM-only test.
# No target program is run. Every failing check returns before switch_root.
trial_args() (
    printf '%s  %s\n' PROC_PIN /proc/cmdline DT_PIN /proc/device-tree/chosen/bootargs |
        bb sha256sum -s -c - || exit 1
)
trial_absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
trial_directory() { [ -d "$1" ] && [ ! -L "$1" ]; }
trial_clean_ext4() (
    # Bytes 56..59 and 96..99 in the superblock, little endian. Require
    # EXT4_VALID_FS alone and refuse NEEDS_RECOVERY. Never replay a journal.
    set -- $(bb od -An -tu1 -j1080 -N4 "$1") $(bb od -An -tu1 -j1120 -N4 "$1")
    [ "$#" = 8 ] && [ "$1:$2:$3:$4" = 83:239:1:0 ] && [ "$(( $5 & 4 ))" = 0 ]
)
trial_files() (
    trial_directory "$1" && [ "$(bb readlink -f "$1")" = "$1" ] || exit 10
    cd "$1" || exit 10
    [ "$(bb stat -c %u:%g:%a .)" = 0:0:755 ] || exit 10
    for p in TRIAL_PARENTS; do trial_directory "$p" || exit 11; done
    for p in TRIAL_FILES; do [ -f "$p" ] && [ ! -L "$p" ] || exit 12; done
    # One stat call for the entire set, with a bound on the size of each file.
    metadata=$(bb stat -c '%n %u:%g:%a:%h:%s' TRIAL_FILES) || exit 13
    printf '%s\n' "$metadata" | bb sha256sum | bb grep -Fxq 'METADATA_PIN  -' || exit 13
    bb sha256sum -s -c - <<'TRIAL_FILES_END' || exit 14
TRIAL_DIGESTS
TRIAL_FILES_END
    while read -r p target; do
        [ -L "$p" ] && [ "$(bb readlink "$p")" = "$target" ] || exit 15
    done <<'TRIAL_LINKS_END'
TRIAL_LINKS
TRIAL_LINKS_END
    [ "$(bb awk -f usr/libexec/marble-policy-launch/select.awk /proc/cmdline)" = candidate ] || exit 16
    for path in etc/systemd/system usr/lib/systemd/system usr/local/lib/systemd/system etc/systemd/system.control; do
        trial_absent "$path" && continue
        trial_directory "$path" && [ "$(bb readlink -f "$path")" = "$1/$path" ] || exit 17
        for u in home.mount home.automount droid-hal-init.service marble-ab-mark-successful.service; do
            item=$path/$u
            case "$item" in
                etc/systemd/system/marble-ab-mark-successful.service|usr/lib/systemd/system/droid-hal-init.service) ;;
                *) trial_absent "$item" || exit 18 ;;
            esac
        done
        for k in service.d marble-.service.d marble-ab-.service.d marble-ab-mark-.service.d \
            marble-ab-mark-successful.service.d droid-.service.d droid-hal-.service.d \
            droid-hal-init.service.d marble-ir.service.d; do
            sub=$path/$k
            trial_absent "$sub" && continue
            trial_directory "$sub" || exit 19
            for f in "$sub"/*.conf; do
                trial_absent "$f" && continue
                case "$f" in
                    ALLOWED_RULES) ;;
                    *) exit 20 ;;
                esac
            done
        done
    done
    for p in etc/systemd/system/multi-user.target.wants/marble-ir.service \
        etc/systemd/system/sockets.target.wants/sshd.socket run/systemd run/marble-hardware; do
        trial_absent "$p" || exit 21
    done
)
trial_overlay() (
    base=/run/marble-trial
    lower=$base/source/marble-trial9
    store=$base/memory
    trial_directory "$base" && trial_directory "$base/source" && trial_absent "$store" || exit 30
    trial_directory /sysroot && [ -z "$(bb ls -A /sysroot)" ] || exit 31
    bb awk -v where="$base/source" '$2==where && $4~/^ro(,|$)/ {seen++} END {exit(seen!=1)}' /proc/mounts || exit 32
    trial_files "$lower" || exit 33
    bb mkdir -m 700 "$store" || exit 34
    bb mount -n -t tmpfs -o mode=0700,size=512m,nodev tmpfs "$store" || exit 35
    bb mkdir -m 755 "$store/upper" || exit 36
    bb mkdir -m 700 "$store/work" || exit 36
    bb mount -n -t overlay -o "lowerdir=$lower,upperdir=$store/upper,workdir=$store/work" overlay /sysroot || exit 37
    bb awk '$2=="/sysroot" && $3=="overlay" && $4~/^rw(,|$)/ {seen++} END {exit(seen!=1)}' /proc/mounts || exit 38
    # Do not expose the containing filesystem or the writable layer directly
    # to the guest. Overlayfs retains its own references after detachment.
    bb umount -l "$base/source" && bb umount -l "$store" || exit 39
    trial_absent "$lower" && trial_absent "$store/upper" || exit 40
    trial_files /sysroot || exit 41
)
