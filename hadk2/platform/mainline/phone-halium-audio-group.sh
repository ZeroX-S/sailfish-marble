#!/bin/sh
# Replay the v9 audio membership in a development RAM root before user login.
set -eu
export PATH=/usr/bin:/usr/sbin:/bin:/sbin

fail()
{
    printf 'marble_ram_audio_group=blocked|reason=%s\n' "$1"
    exit 1
}

[ "$#" -eq 0 ] || fail unexpected-arguments
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail unexpected-kernel-or-uid
[ -r /marble-net/mainline-identity ] || fail missing-development-identity
read -r run profile board < /marble-net/mainline-identity || fail invalid-development-identity
case "$profile:$board" in physical:marble|qemu-virtio:other) ;; *) fail unexpected-board ;; esac
grep -Fxq 'ID=sailfishos' /etc/sailfish-release &&
    grep -Fxq 'VERSION_ID=5.3.0.26' /etc/sailfish-release || fail unexpected-sailfish-release
for path in / /etc /etc/passwd /etc/group /etc/gshadow; do
    [ ! -L "$path" ] && [ "$(findmnt -nr -o FSTYPE --target "$path")" = tmpfs ] ||
        fail account-files-not-in-ram
done
[ -f /etc/passwd ] && [ -f /etc/group ] || fail account-files-missing
if ! uid=$(id -u defaultuser 2>/dev/null); then
    printf '%s\n' 'marble_ram_audio_group=deferred|reason=defaultuser-not-created'
    exit 0
fi
[ "$uid" = 100000 ] || fail unexpected-defaultuser-uid
getent group audio >/dev/null || fail missing-stock-audio-group
case " $(id -nG defaultuser) " in
    *' audio '*)
        printf '%s\n' 'marble_ram_audio_group=ready|status=already-member|scope=ram-account'
        exit 0
        ;;
esac
[ ! -e "/run/user/$uid" ] && [ ! -e "/run/systemd/users/$uid" ] ||
    fail defaultuser-session-already-created
command -v usermod >/dev/null || fail stock-usermod-unavailable
usermod -a -G audio defaultuser || fail stock-usermod-failed
case " $(id -nG defaultuser) " in
    *' audio '*) printf '%s\n' 'marble_ram_audio_group=ready|status=added|scope=ram-account' ;;
    *) fail stock-audio-membership-unverified ;;
esac
