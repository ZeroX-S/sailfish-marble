#!/bin/sh
# Run on the v2 Sailfish root. All credentials remain with the official providers.
set -eu
export LC_ALL=C
umask 077
die() { echo "$*" >&2; exit 1; }
usage() { die 'usage: install-fingerprint-v3.sh [--dry-run] [--device-lock | --restore-device-lock]'; }
mode=hal
dry=no
for arg do
    case $arg in
        --dry-run) dry=yes ;;
        --device-lock) [ "$mode" = hal ] || usage; mode=forward ;;
        --restore-device-lock) [ "$mode" = hal ] || usage; mode=reverse ;;
        *) usage ;;
    esac
done
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
cd "$pack"
if ! grep -Fxq ID=sailfishos /etc/sailfish-release || ! grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release; then
    die 'Requires Sailfish OS 5.3.0.22.'
fi
[ "$(id -u)" = 0 ] || die 'Run as root to verify the installed payload and RPM transaction.'
sha256sum -c SHA256SUMS >/dev/null || die 'Pack integrity check failed.'
# The same lock serializes the HAL edit and both directions of the RPM transaction.
exec 9>/run/marble-fingerprint-v3.lock
flock -n 9 || die 'Another fingerprint installer is running.'
scratch=$(mktemp -d /run/fingerprint-v3.XXXXXX)
stage=
trap 'rm -rf "$scratch"; if [ -n "$stage" ]; then rm -f "$stage"; fi' 0
trap 'exit 1' HUP INT TERM

p=/usr/libexec/marble-fingerprint
watch=marble-fingerprint-ready.path
unitdir=/usr/lib/systemd/system
if [ "$mode" = hal ]; then
    [ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ] || die 'Unexpected kernel release.'
    (cd / && sha256sum -c "$pack/V2-SHA256SUMS" >/dev/null) || die 'The installed fingerprint-v2 base differs from the tested build.'
    list=$p/OTA-SHA256SUMS
    candidate=payload/usr/libexec/marble-fingerprint/OTA-SHA256SUMS
    # The view may be inactive before the first trial. The v2 runner verifies the full list at every start.
    manager=system_ext/bin/hwservicemanager
    if [ -d /mnt/marble-hal/system_ext/bin ]; then
        (cd /mnt/marble-hal && sha256sum -c -) <<'PIN' >/dev/null || die 'Slot-B hwservicemanager digest mismatch.'
4c349c02b1d0b4d61d8996f4a112dda7c95041bb33e4303fa3f7a785eb2b972a  system_ext/bin/hwservicemanager
PIN
    fi
    watchfile=payload$unitdir/$watch
    if [ -e "$unitdir/$watch" ]; then cmp -s "$watchfile" "$unitdir/$watch" || die 'Unexpected installed fingerprint path unit.'; fi
    if cmp -s "$candidate" "$list" && cmp -s "$watchfile" "$unitdir/$watch"; then echo 'Fingerprint v3 HAL closure already installed.'; exit 0; fi
    if ! cmp -s "$candidate" "$list"; then
        printf '%s  %s\n' 7902aa41985d5669c4221d108ee0704a257655a9f9b65dd0e2f4235427760d88 "$list" | sha256sum -c - >/dev/null || die 'Unexpected installed OTA closure.'
    fi
    if [ "$dry" = yes ]; then echo "HAL dry-run passed. One additional pinned OTA path: $manager"; exit 0; fi
    case $(systemctl show -p ActiveState --value marble-fp-hal.service) in
        inactive|failed) ;; *) die 'Stop the active marble-fp-hal trial before updating its closure.' ;;
    esac
    stage=$(mktemp "$p/.OTA-SHA256SUMS.XXXXXX")
    cp "$candidate" "$stage"
    chmod 0644 "$stage"
    mv -f "$stage" "$list"
    stage=
    stage=$(mktemp "$unitdir/.fingerprint-path.XXXXXX")
    cp "$watchfile" "$stage"
    chmod 0644 "$stage"
    mv -f "$stage" "$unitdir/$watch"
    stage=
    systemctl daemon-reload
    echo 'Fingerprint v3 HAL closure installed.'
    exit 0
fi

old='jolla-devicelock-daemon-encsfa jolla-devicelock-plugin-encsfa'
new='sailfish-devicelock-fpd sailfish-devicelock-libs'
plugin=/usr/lib64/qt5/plugins/devicelock
state=/usr/share/lipstick/devicelock
if [ "$mode" = forward ]; then
    if ! cmp -s "$p/OTA-SHA256SUMS" payload/usr/libexec/marble-fingerprint/OTA-SHA256SUMS ||
        ! cmp -s "$unitdir/$watch" "payload$unitdir/$watch"; then
        die 'Install the v3 HAL delta before switching the lock provider.'
    fi
    rpm -q sailfish-fpd sailfish-fpd-slave-binder >/dev/null || die 'Install the fingerprint-v2 Sailfish daemon and Binder slave first.'
    add=$new; remove=$old; provider=encsfa-fpd
    sourceunit=jolla-devicelock-encsfa.service; unit=sailfish-devicelock-encsfa-fpd.service
else
    add=$old; remove=$new; provider=encsfa
    sourceunit=sailfish-devicelock-encsfa-fpd.service; unit=jolla-devicelock-encsfa.service
fi

# Resolve against four SHA-256-pinned RPMs from the signed release index, in a private repository.
mkdir "$scratch/rpms" "$scratch/repos"
cp rpms/*.rpm "$scratch/rpms/"
awk '$2 ~ /^rpms\// { print }' SHA256SUMS >"$scratch/pins"
(cd "$scratch" && sha256sum -c pins >/dev/null)
cat >"$scratch/repos/verified.repo" <<EOF
[release]
name=Fingerprint v3 verified Sailfish 5.3.0.22 RPMs
type=plaindir
baseurl=dir:$scratch/rpms
enabled=1
gpgcheck=0
EOF
zypp() {
    zypper --non-interactive --reposd-dir "$scratch/repos" --cache-dir "$scratch/cache" \
        --pkg-cache-dir "$scratch/cache/packages" --solv-cache-dir "$scratch/cache/solv" \
        --raw-cache-dir "$scratch/cache/raw" "$@"
}
set --
count=0
check_target() {
    name=$1
    case $name in jolla-*) edition=0.3.4-1.9.8.jolla ;; *) edition=1.2.0-1.3.16.jolla ;; esac
    rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' "$name" >"$scratch/installed" 2>/dev/null || return 1
    [ "$(cat "$scratch/installed")" = "$edition.aarch64" ] || die "Unexpected installed version of $name."
}
: >"$scratch/expected"
for name in $add; do
    if ! check_target "$name"; then
        echo "to-install $name" >>"$scratch/expected"; count=$((count+1))
    fi
    set -- "$@" "$name"
done
for name in $remove; do
    if check_target "$name"; then
        echo "to-remove $name" >>"$scratch/expected"; count=$((count+1))
        set -- "$@" "-$name"
    fi
done

if [ "$count" -gt 0 ]; then
    for path in "$state"/.sfa_lock.enc.backup "$state"/.devicelock.enc.backup "$state"/.devicelock.time.backup; do
        [ ! -e "$path" ] && [ ! -L "$path" ] || die "Existing RPM scriptlet backup requires review: $path"
    done
    zypp refresh >/dev/null
    zypp --no-refresh --xmlout install --dry-run --download-only --no-recommends -- "$@" >"$scratch/plan.xml"
    xml() { xmllint --xpath "$1" "$scratch/plan.xml"; }
    [ "$(xml 'string(/stream/install-summary/@packages-to-change)')" = "$count" ] || die 'Solver proposed additional package changes.'
    while read -r action name; do
        [ "$(xml "count(/stream/install-summary/$action/solvable[@name='$name' and @arch='aarch64'])")" = 1 ] || die "Unexpected solver plan for $name."
    done <"$scratch/expected"
    [ "$(xml 'count(//fileconflict)')" = 0 ] || die 'RPM file conflict.'
    cat "$scratch/expected"
fi
if [ "$dry" = yes ]; then echo "Device Lock dry-run passed ($count RPM changes)."; exit 0; fi
if [ "$count" -gt 0 ]; then
    zypp --no-refresh install --download-in-advance --no-recommends -- "$@"
fi
for name in $add; do check_target "$name" || die "Missing $name after transaction."; done
for name in $remove; do
    if rpm -q "$name" >/dev/null 2>&1; then die "Unexpected $name after transaction."; fi
done
# The outgoing encsfa %postun deletes even the incoming RPM's recovery alias.
# The new RPM owns a symlink. The old RPM owns a ghost path and creates it in %post.
aliaspath=$plugin/encpartition
owner=$(rpm -qf --qf '%{NAME}' "$aliaspath")
case "$provider/$owner" in encsfa-fpd/sailfish-devicelock-fpd|encsfa/jolla-devicelock-plugin-encsfa) ;; *) die 'Recovery alias ownership mismatch.' ;; esac
if [ "$mode" = forward ]; then
    rpm -q --qf '[%{FILENAMES} %{FILELINKTOS}\n]' "$owner" | grep -Fx "$aliaspath $provider" >/dev/null || die 'Unexpected RPM recovery alias.'
else
    rpm -q --qf '[%{FILENAMES} %{FILEFLAGS:fflags}\n]' "$owner" | grep -Fx "$aliaspath g" >/dev/null || die 'Unexpected RPM ghost path.'
fi
[ -x "$plugin/$provider" ] || die 'Device Lock provider executable missing.'
if [ ! -L "$aliaspath" ] || [ "$(readlink "$aliaspath")" != "$provider" ]; then
    [ ! -e "$aliaspath" ] || [ -L "$aliaspath" ] || die 'Recovery alias is a non-symlink file.'
    stage=$plugin/.marble-encpartition.$$
    ln -s "$provider" "$stage"
    mv -f "$stage" "$aliaspath"
    stage=
fi
# Complete (or resume) the handover only after the replacement and its recovery alias exist.
systemctl daemon-reload
[ "$(systemctl show --value -p Id nemo-devicelock.service)" = "$unit" ] || die 'Unexpected systemd Device Lock alias.'
if systemctl is-active --quiet "$sourceunit"; then systemctl stop "$sourceunit"; fi
systemctl start nemo-devicelock.socket "$unit"
systemctl is-active --quiet "$unit" && [ -S /run/nemo-devicelock/socket ] || die 'Device Lock activation failed.'
if [ "$mode" = forward ]; then
    systemctl enable "$watch"
    systemctl start "$watch"
    # PathChanged handles the next registrations. Handle an already-running trial as well.
    if [ -f /run/marble-fingerprint/backend-goodix ] && [ -f /run/marble-fingerprint/gatekeeper-ready ]; then systemctl start sailfish-fpd.service; fi
elif [ -f "$unitdir/$watch" ]; then
    systemctl disable --now "$watch"
fi
echo "Device Lock active: $unit. Recovery alias: $provider."
