#!/bin/sh
set -eu
umask 077
bundle=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
release=5.10.245-gki-g992742f9cdcc
state=/var/lib/marble-polish-v1
units=/etc/systemd/system
system_path=/usr/lib/systemd/system
action=$1
components=$2
die() { printf 'marble-polish: %s\n' "$*" >&2; exit 1; }
exists() { [ -e "$1" ] || [ -L "$1" ]; }

plan() {
    if [ "$components" = all ] || [ "$components" = power ]; then
        cat <<PLAN
0644 $units/marble-cpu-governor.service
0755 /usr/libexec/marble-power/cpu-governor
link $units/multi-user.target.wants/marble-cpu-governor.service
PLAN
    fi
    if [ "$components" = all ] || [ "$components" = radio ]; then
        cat <<PLAN
0644 $units/marble-efs-shadow.service
0644 $units/marble-modem-prepare.service.d/95-marble-efs-shadow.conf
0644 $units/marble-radio-hal.service.d/95-marble-boot.conf
0755 /usr/libexec/marble-modem/efs-shadow
0755 /usr/libexec/marble-modem/seed-modem-rfs
ofono /etc/ofono/main.conf
modules /etc/modules-load.d/95-marble-peripherals.conf
link $units/multi-user.target.wants/marble-efs-shadow.service
link $units/multi-user.target.wants/marble-radio-hal.service
link $units/multi-user.target.wants/ofono.service
link $units/marble-radio-hal.service.wants/marble-netd-hal.service
link $units/marble-radio-hal.service.wants/marble-volte-trial.service
PLAN
    fi
    if [ "$components" = all ] || [ "$components" = ir ]; then
        cat <<PLAN
0644 /lib/modules/$release/extra/marble/ir-spi.ko
0644 /etc/udev/rules.d/80-marble-ir.rules
PLAN
    fi
}

part() { [ "$components" = all ] || [ "$components" = "$1" ]; }

fragment() {
    path=$(systemctl show -p FragmentPath "$1")
    case "$path" in
        "FragmentPath=$units/$1"|"FragmentPath=$system_path/$1")
            printf '%s\n' "${path#FragmentPath=}" ;;
        *) die "$1 has no installed unit in the expected systemd paths" ;;
    esac
}

preflight_radio() {
    for unit in marble-modem-prepare marble-radio-hal marble-netd-hal marble-volte-trial ofono; do
        fragment "$unit.service" >/dev/null
    done
    for file in /usr/libexec/marble-modem/modem-control /usr/libexec/marble-modem/hal-state \
        /usr/libexec/marble-modem/run-hal /usr/libexec/marble-volte-v1/marble-netd-hal \
        /usr/libexec/marble-volte-v1/start-trial /usr/sbin/ofonod; do
        [ -x "$file" ] || die "missing radio baseline file $file"
    done
    after=$(systemctl show -p After ofono.service)
    case " ${after#After=} " in
        *' marble-radio-hal.service '*) ;;
        *) die 'ofono.service is missing the radio HAL ordering from the VoLTE baseline' ;;
    esac
    bindings=$(systemctl cat ofono.service)
    for device in binder hwbinder; do
        printf '%s\n' "$bindings" |
            grep -Fxq "BindPaths=/run/marble-p3-hal/binderfs/$device:/dev/$device" ||
            die "ofono.service is missing the private $device mapping from the VoLTE baseline"
    done
}

check_path() {
    parent=${1%/*}
    while [ -n "$parent" ]; do
        if [ -L "$parent" ]; then die "symlink parent $parent"; fi
        if [ -e "$parent" ] && [ ! -d "$parent" ]; then die "invalid directory $parent"; fi
        parent=${parent%/*}
    done
}

make_parents() {
    [ ! -d "$1" ] || return 0
    make_parents "${1%/*}"
    printf '%s\n' "$1" >> "$state/created-dirs"
    mkdir -m 0755 "$1"
}

capture() {
    kind=$1 target=$2
    old=$draft/old$target new=$draft/new$target
    basename=${target##*/}
    resolved=
    check_path "$target"
    mkdir -p "${old%/*}" "${new%/*}"
    if exists "$target"; then
        case "$kind" in
            link)
                [ -L "$target" ] || die "expected a systemd symlink at $target"
                resolved=$(readlink -f "$target")
                case "$resolved" in
                    "$units/$basename"|"$system_path/$basename") ;;
                    *) die "unexpected service link at $target" ;;
                esac ;;
            *)
                [ -f "$target" ] && [ ! -L "$target" ] &&
                    [ "$(stat -c '%u:%h' "$target")" = 0:1 ] ||
                    die "expected a root-owned regular file at $target" ;;
        esac
        cp -a "$target" "$old"
    fi
    case "$kind" in
        link)
            case "$basename" in
                marble-cpu-governor.service|marble-efs-shadow.service) dest=$units/$basename ;;
                *) dest=$(fragment "$basename") ;;
            esac
            if [ -L "$old" ] && [ "$resolved" = "$dest" ]; then
                cp -a "$old" "$new"
            else
                ln -s "$dest" "$new"
            fi ;;
        modules)
            if [ -f "$old" ]; then
                awk '$0 !~ /^[[:space:]]*(nfc_i2c|qcom-i2c-pmic|qcom_pm8008-regulator)[[:space:]]*$/' \
                    < "$old" > "$new.tmp"
            else
                : > "$new.tmp"
            fi
            cat "$new.tmp" "$bundle/payload$target" > "$new"
            rm "$new.tmp"
            chmod 0644 "$new" ;;
        ofono)
            if [ -f "$old" ]; then
                awk '
                    /^[[:space:]]*\[/ {
                        group = /^[[:space:]]*\[ModemManager\][[:space:]]*$/
                        if (group) {
                            if (++sections > 1) exit 1
                            print
                            print "AutoSelectDataSim=once"
                            next
                        }
                    }
                    group && /^[[:space:]]*AutoSelectDataSim[[:space:]]*=/ {next}
                    {print}
                ' "$old" > "$new"
                if ! grep -Eq '^[[:space:]]*\[ModemManager\][[:space:]]*$' "$new"; then
                    printf '\n' >> "$new"
                    cat "$bundle/payload$target" >> "$new"
                fi
                chmod "$(stat -c %a "$old")" "$new"
                chown "$(stat -c %u:%g "$old")" "$new"
            else
                install -m 0644 "$bundle/payload$target" "$new"
            fi ;;
        *) install -m "$kind" "$bundle/payload$target" "$new" ;;
    esac
}

same() {
    if [ -L "$1" ] || [ -L "$2" ]; then
        [ -L "$1" ] && [ -L "$2" ] && [ "$(readlink "$1")" = "$(readlink "$2")" ]
    elif [ -f "$1" ] && [ -f "$2" ]; then
        cmp -s "$1" "$2" && [ "$(stat -c '%a:%u:%g' "$1")" = "$(stat -c '%a:%u:%g' "$2")" ]
    else
        ! exists "$1" && ! exists "$2"
    fi
}

replace() (
    source=$1 target=$2
    same "$source" "$target" && return 0
    if ! exists "$source"; then
        rm -f -- "$target"
        return
    fi
    make_parents "${target%/*}"
    # Keep the atomic rename on the destination filesystem.
    swap=$(mktemp -d "${target%/*}/.marble-polish.XXXXXX")
    trap 'rm -rf -- "$swap"' 0
    trap 'exit 1' HUP INT TERM
    cp -a "$source" "$swap/file"
    mv -Tf "$swap/file" "$target"
)

refresh() {
    if grep -q '/ir-spi\.ko$' "$state/plan"; then depmod -a "$release"; fi
    systemctl daemon-reload
}

check_rollback() {
    while read -r kind target; do
        check_path "$target"
        if ! same "$target" "$state/new$target" && ! same "$target" "$state/old$target"; then
            die "local changes at $target"
        fi
    done < "$state/plan"
}

restore() {
    check_rollback
    while read -r kind target; do replace "$state/old$target" "$target"; done < "$state/plan"
    refresh
    tac "$state/created-dirs" | while IFS= read -r parent; do rmdir "$parent" 2>/dev/null || :; done
    rm -rf -- "$state"
}

case "$components" in all|power|radio|ir) ;; *) die "unknown component $components" ;; esac
case "$action" in
    --dry-run)
        (cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
        plan
        exit 0 ;;
    --rollback-dry-run)
        [ -r "$state/plan" ] || die 'no saved transaction'
        check_rollback
        cat "$state/plan"
        exit 0 ;;
    --apply|--rollback) ;;
    *) die "unknown action $action" ;;
esac
[ "$(id -u)" = 0 ] || die 'root required'
if ! grep -Eq '^ID="?sailfishos"?$' /etc/os-release ||
   ! grep -Eq '^VERSION_ID="?5\.3\.0\.22"?$' /etc/os-release; then
    die 'expected Sailfish OS 5.3.0.22'
fi
[ "$(uname -m)" = aarch64 ] && [ "$(uname -r)" = "$release" ] || die "expected $release on aarch64"
exec 9>/run/marble-polish-v1.lock
flock -n 9 || die 'another transaction is running'
check_path "$state"
[ ! -L "$state" ] || die 'invalid saved transaction path'
if [ "$action" = --rollback ]; then
    [ -f "$state/plan" ] || die 'no saved transaction'
    restore
    printf 'marble_polish_rollback=restored\n'
    exit 0
fi

(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
! exists "$state" || die 'saved transaction exists. Roll it back before applying again'
if part radio; then preflight_radio; fi
if part ir; then [ -d "/lib/modules/$release" ] || die 'missing kernel module directory'; fi
draft=$(mktemp -d /var/lib/.marble-polish-v1.XXXXXX)
published=no
cleanup() {
    rc=$?
    trap - 0
    if [ "$rc" -ne 0 ]; then
        if [ "$published" = yes ]; then
            # A recoverable error restores the original files. Keep the journal if
            # restoration itself fails so rollback can be retried.
            set +e
            (set -e; restore)
            if [ "$?" -ne 0 ]; then
                printf 'marble-polish: saved recovery journal at %s\n' "$state" >&2
            fi
        else
            rm -rf -- "$draft"
        fi
    fi
    exit "$rc"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
plan > "$draft/plan"
: > "$draft/created-dirs"
while read -r kind target; do capture "$kind" "$target"; done < "$draft/plan"
mv -T "$draft" "$state"
published=yes
while read -r kind target; do replace "$state/new$target" "$target"; done < "$state/plan"
refresh
printf 'marble_polish_install=staged|components=%s|activation=next-boot\n' "$components"
