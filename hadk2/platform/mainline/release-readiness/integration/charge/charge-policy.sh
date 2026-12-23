#!/bin/sh
# Sourced into the offline derived init only. Never infer boot reason from
# external power. Device firmware propagation must be established separately.
marble_boot_target() (
    set -f
    mode= unit=
    IFS=' 	'
    # Only inspect named fields. No evaluation or expansion of boot parameters.
    # shellcheck disable=SC2086
    for arg in $1; do
        case "$arg" in
            --) break ;;
            androidboot.mode=*)
                [ -z "$mode" ] || return 2
                mode=${arg#*=}
                case "$mode" in charger|normal) ;; *) return 2 ;; esac ;;
            systemd.unit=*)
                [ -z "$unit" ] || return 2
                unit=${arg#*=}
                [ -n "$unit" ] || return 2 ;;
        esac
    done
    case "$mode:$unit" in
        charger:|charger:actdead.target|:actdead.target) printf '%s\n' actdead.target ;;
        charger:*|normal:actdead.target) return 2 ;;
        *) printf '%s\n' default ;;
    esac
)
marble_charge_setup() {
    # RAM filesystem in early init. No persistent service enablement changes.
    [ "$#" -eq 1 ] && [ -d "$1" ] && [ ! -L "$1" ] || return 1
    [ ! -e "$1/systemd" ] && [ ! -L "$1/systemd" ] || return 1
    bb mkdir -p "$1/systemd/system" "$1/systemd/boot-status" || return 1
    for name in sshd.socket sshd.service sshd@.service sshd-keys.service runlevel-user-done.service;do
        bb ln -s /dev/null "$1/systemd/system/$name" || return 1
    done
}
