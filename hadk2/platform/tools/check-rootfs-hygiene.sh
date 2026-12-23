#!/bin/sh
# Verify the live Marble root, including the assets now owned by RPM.
set -u
export LC_ALL=C
errors=0
fail()
{
    printf 'FAIL|check=%s\n' "$1" >&2
    errors=$((errors + 1))
}

root_device=$(stat -c '%d' /) || exit 1
check_path()
{
    path=$1
    kind=$2
    mode=$3
    if [ "$kind" = dir ]; then
        [ -d "$path" ] || return 1
    else
        [ -f "$path" ] || return 1
    fi
    [ ! -L "$path" ] &&
        [ "$(readlink -f "$path")" = "$path" ] &&
        [ "$(stat -c '%d:%a:%u:%g' "$path")" = "$root_device:$mode:0:0" ]
}

shared_ok=0
for path in / /usr /usr/lib /usr/lib/systemd /usr/lib/systemd/system /usr/libexec /usr/share /usr/share/licenses; do
    if check_path "$path" dir 755; then
        shared_ok=$((shared_ok + 1))
    else
        fail "$path"
    fi
done

# RPM returns 1 for ordinary verification differences. Only accept its
# documented file-status records and reject missing rows or diagnostic errors.
# Stock Sailfish OS systemd-tmpfiles assigns group utmp to btmp/wtmp/utmp and
# systemd-journal to /var/log/journal; allow ONLY those exact group-only rows
# when the live owner:group matches root:utmp or root:systemd-journal.
is_stock_systemd_tmpfiles_group()
{
    target=$1
    case "$target" in
        /var/log/btmp|/var/log/wtmp|/var/run/utmp)
            [ "$(stat -c '%u:%G' "$target" 2>/dev/null)" = "0:utmp" ]
            ;;
        /var/log/journal)
            [ "$(stat -c '%u:%G' "$target" 2>/dev/null)" = "0:systemd-journal" ]
            ;;
        *)
            return 1
            ;;
    esac
}

for package in filesystem systemd; do
    count=error
    if rpm -q "$package" >/dev/null; then
        rc=0
        verification=$(rpm -V "$package" 2>&1) || rc=$?
        if [ "$rc" -eq 0 ] || { [ "$rc" -eq 1 ] && [ -n "$verification" ]; }; then
            ug_lines=$(printf '%s\n' "$verification" | awk '
                /^$/ { next }
                /^[SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?][SM5DLUGTP.?] / {
                    u = substr($0,6,1)
                    g = substr($0,7,1)
                    if (u != "." || g != ".") {
                        path = $0
                        sub(/^[^ ]+ +([cdglr] +)?/, "", path)
                        print u g " " path
                    }
                    next
                }
                { exit 1 }
            ')
            if [ $? -eq 0 ]; then
                count=0
                if [ -n "$ug_lines" ]; then
                    while IFS= read -r row; do
                        flags=${row%% *}
                        target=${row#* }
                        if [ "$package" = systemd ] && [ "$flags" = ".G" ] && is_stock_systemd_tmpfiles_group "$target"; then
                            continue
                        fi
                        count=$((count + 1))
                    done <<EOF_UG
$ug_lines
EOF_UG
                fi
            fi
        fi
    fi
    printf 'rpm_verify|package=%s|ug=%s\n' "$package" "$count"
    [ "$count" = 0 ] || fail "rpm_verify_$package"
done

scan()
{
    label=$1
    shift
    if matches=$(find / -xdev -path /home -prune -o "$@" -exec printf x \;); then
        count=${#matches}
    else
        count=error
    fi
    printf 'rootfs_scan|check=%s|count=%s\n' "$label" "$count"
    [ "$count" = 0 ] || fail "$label"
}
scan uid501 -user 501
scan mac_metadata \( -name '._*' -o -name '.DS_Store' \)

assets_ok=0
for path in /usr/share/marble-voice/routes/earpiece.bin /usr/share/marble-voice/routes/headset.bin \
            /usr/share/marble-voice/routes/speaker.bin /usr/share/licenses/marble-fingerprint; do
    case "$path" in
        *.bin) kind=file; mode=644 ;;
        *) kind=dir; mode=755 ;;
    esac
    if check_path "$path" "$kind" "$mode" && rpm -qf "$path" >/dev/null; then
        assets_ok=$((assets_ok + 1))
    else
        fail "$path"
    fi
done

printf 'rootfs_hygiene|shared_dirs=%s|rpm_owned_assets=%s|errors=%s\n' "$shared_ok" "$assets_ok" "$errors"
[ "$errors" -eq 0 ]
