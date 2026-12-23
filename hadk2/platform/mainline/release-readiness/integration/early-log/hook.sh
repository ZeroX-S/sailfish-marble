#!/bin/sh
# Both routines run in subshells. They never alter the PID 1 environment,
# original mountpoint handling, recovery choice or root selection.
marble_log_head() (
    umask 077
    dir=/run/marble-early-log
    [ -d /run ] && [ ! -L /run ] || exit 1
    bb mkdir -m 700 "$dir" || exit 1
    [ -f /bin/marble-window ] && [ ! -L /bin/marble-window ] || exit 1
    /bin/marble-window begin > "$dir/begin.tmp" || exit 1
    bb mv "$dir/begin.tmp" "$dir/begin" || exit 1
)
marble_log_handoff() (
    umask 077
    dir=/run/marble-early-log
    base=/run/systemd/system
    unit=marble-early-log.service
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -s "$dir/begin" ] || exit 1
    [ ! -e "$dir/reader" ] && [ ! -L "$dir/reader" ] || exit 1
    for path in /run/systemd "$base" "$base/sysinit.target.wants";do
        [ ! -L "$path" ] || exit 1
        if [ ! -d "$path" ];then bb mkdir -m 755 "$path" || exit 1;fi
    done
    for path in "$base/$unit" "$base/sysinit.target.wants/$unit" "/sysroot/etc/systemd/system/$unit" "/sysroot/usr/lib/systemd/system/$unit";do
        [ ! -L "$path" ] && [ ! -e "$path" ] || exit 1
    done
    bb cp /bin/marble-window "$dir/reader" || exit 1
    bb chmod 700 "$dir/reader" || exit 1
    echo "READER_PIN  $dir/reader" |bb sha256sum -s -c - || exit 1
    bb cat > "$dir/$unit" <<'MARBLE_UNIT' || exit 1
UNIT_BODY
MARBLE_UNIT
    "$dir/reader" switch > "$dir/switch.tmp" || exit 1
    bb mv "$dir/switch.tmp" "$dir/switch" || exit 1
    bb mv "$dir/$unit" "$base/$unit" || exit 1
    # Only the final link requests the service. Normal boot remains independent.
    if ! bb ln -s "../$unit" "$base/sysinit.target.wants/$unit";then
        bb rm -f "$base/$unit"
        exit 1
    fi
)
