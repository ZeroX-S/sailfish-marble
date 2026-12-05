#!/bin/bash
# Run in Lima with guest-inputs extracted into a fresh, task-owned directory.
set -euo pipefail
work=$1
base=/var/lib/marble-hadk
seed=$base/build-droidmedia-v1/hvf-codec-root
release=5.10.245-gki-g992742f9cdcc
root=$work/root
inputs=$work/guest-inputs
mkdir "$root"
cp -a --reflink=auto "$seed/." "$root/"
units=$root/etc/systemd/system
radio=$root/usr/libexec/marble-modem
volte=$root/usr/libexec/marble-volte-v1
opt=$root/opt/marble-polish
mkdir -p "$radio" "$volte" "$opt" "$root/etc/ofono" "$root/etc/modules-load.d"
cp -a "$inputs/bundle/." "$opt/"
(
    cd "$opt"
    sha256sum -c SHA256SUMS >/dev/null
)
# Use the kernel's normal module index. Copy only the available board-independent
# helpers from the seed. The shipped transaction will add the verified IR module.
moddir=$root/lib/modules/$release
unlink "$moddir"
mkdir "$moddir"
cp -a "$seed/usr/local/lib/marble-display-modules/." "$moddir/"
for index in modules.order modules.builtin modules.builtin.modinfo; do
    cp "$base/marble-core-pidns/$index" "$moddir/"
done
depmod -b "$root" "$release"

# Preserve the production dependency graph and use stand-ins at hardware entry points.
for unit in "$inputs/units/"*.service; do
    install -m 0644 "$unit" "$root/usr/lib/systemd/system/"
done
# The codec guest masks this unrelated service. Restore the packaged oFono unit
# in the new fixture so the regular daemon can claim its D-Bus name.
if [ "$(readlink "$units/ofono.service")" = /dev/null ]; then unlink "$units/ofono.service"; fi
mkdir -p "$units/ofono.service.d"
install -m 0644 "$inputs/units/ofono-volte-v1.conf" "$units/ofono.service.d/99-marble-volte-v1.conf"
mkdir -p "$root/usr/share/marble-modem"
install -m 0644 "$inputs/ril_subscription.conf" "$root/usr/share/marble-modem/ril_subscription.conf"
touch "$root/etc/ofono/ril_subscription.conf"
for service in marble-hw-prep marble-hal-mounts; do
    cat > "$units/$service.service" <<'UNIT'
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/true
UNIT
done

cat > "$radio/modem-control" <<'SCRIPT'
#!/bin/sh
set -eu
if [ "$1" = prepare ]; then
    cmp /run/marble-p3-efs/boot-id /proc/sys/kernel/random/boot_id
    grep -Fxq synthetic-rfs /run/marble-p3-efs/rfs/rfs/msm/mpss/probe
    echo 'fixture_modem_prepare=ordered-after-efs'
fi
SCRIPT
cat > "$radio/hal-state" <<'SCRIPT'
#!/bin/sh
set -eu
if [ "$1" = start ]; then
    mkdir -p /run/marble-p3-hal/binderfs
    touch /run/marble-p3-hal/binderfs/binder /run/marble-p3-hal/binderfs/hwbinder
fi
SCRIPT
for helper in "$radio"/{run-shadow,run-tftp,run-hal,run-tee,radio-properties} "$volte"/start-trial; do
    cat > "$helper" <<'SCRIPT'
#!/bin/sh
# A PID namespace init must handle TERM explicitly.
trap 'exit 0' TERM
while :; do
    sleep 1 &
    wait "$!"
done
SCRIPT
done
for helper in "$radio"/wait-tee "$volte"/marble-netd-hal; do
    printf '#!/bin/sh\nexit 0\n' > "$helper"
done
chmod 0755 "$radio/"* "$volte/"*
# Exact existing helper bytes for the installer to snapshot and restore.
install -m 0755 "$inputs/old-efs-shadow" "$radio/efs-shadow"
install -m 0755 "$inputs/old-seed-modem-rfs" "$radio/seed-modem-rfs"
mkdir -p "$units/marble-netd-hal.service.d"
cat > "$units/marble-netd-hal.service.d/fixture.conf" <<'UNIT'
[Service]
ExecStartPre=
ExecStart=
ExecStart=/usr/bin/sleep infinity
UNIT

# Test the production service's main command and mount namespace. Only replace
# the handset-presence check, which is independently expected to fail in virt.
mkdir -p "$units/marble-efs-shadow.service.d"
cat > "$units/marble-efs-shadow.service.d/90-fixture.conf" <<'UNIT'
[Service]
ExecStartPre=
ExecStartPre=/bin/sh -ec 'test ! -e /dev/sdf3 && test ! -e /dev/sda && test -b /dev/loop0'
UNIT

cat > "$root/etc/ofono/main.conf" <<'CONFIG'
[ModemManager]
AutoSelectDataSim=off
FixtureKeep=true

[SeparateSection]
OtherFixtureValue=keep
CONFIG
printf 'nfc_i2c\nfixture_existing_module\n' > "$root/etc/modules-load.d/95-marble-peripherals.conf"
mkdir -p "$units/marble-radio-hal.service.wants"
ln -s /usr/lib/systemd/system/marble-netd-hal.service "$units/marble-radio-hal.service.wants/marble-netd-hal.service"

backup=$root/var/lib/marble-efs-approved-backup
install -d -m 0700 "$backup" "$work/persist/rfs/msm/mpss"
echo synthetic-rfs > "$work/persist/rfs/msm/mpss/probe"
for image in modemst1 modemst2 fsg fsc; do
    printf 'synthetic-image:%s\n' "$image" > "$backup/$image"
done
truncate -s 8M "$backup/persist"
mkfs.ext4 -F -q -d "$work/persist" "$backup/persist"
chmod 0400 "$backup"/{modemst1,modemst2,fsg,fsc,persist}
(cd "$backup"; sha256sum modemst1 modemst2 fsg fsc persist > SHA256SUMS; touch COMPLETE)
install -m 0755 "$inputs/guest-checks.sh" "$root/usr/local/libexec/marble-polish-check"
cc -std=c11 -O2 -Wall -Wextra -Werror -static "$inputs/sandbox-check.c" \
    -o "$root/usr/bin/marble-polish-sandbox-check"
cat > "$root/usr/share/applications/marble-polish-sandbox-check.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Marble polish verification
Exec=/usr/bin/marble-polish-sandbox-check

[X-Sailjail]
OrganizationName=org.marble
ApplicationName=marble-polish-sandbox-check
DESKTOP
cat > "$units/marble-polish-seed.service" <<'UNIT'
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/marble-polish-check seed
StandardOutput=journal+console
StandardError=journal+console
UNIT
cat > "$units/marble-polish-check.service" <<'UNIT'
[Unit]
Wants=multi-user.target
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/libexec/marble-polish-check boot
StandardOutput=journal+console
StandardError=journal+console

UNIT
truncate -s 2200M "$work/root.img"
mkfs.ext4 -q -F -d "$root" "$work/root.img"
chmod 0644 "$work/root.img"
