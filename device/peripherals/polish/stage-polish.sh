#!/bin/sh
# Run from the repository root. The verified module comes from build-ir-spi.sh.
set -eu
[ "$#" -eq 2 ] || { echo "usage: $0 VERIFIED_IR_SPI_KO BUNDLE_DIRECTORY" >&2; exit 2; }
module=$1
bundle=$2
source=device/peripherals/polish
modem=device/peripherals/modem
modem_units=systemd/marble-modem
payload=$bundle/payload
put() {
    mkdir -p "$payload/${3%/*}"
    install -m "$1" "$2" "$payload/$3"
}
mkdir -p "$bundle"
for name in install-polish.sh rollback-polish.sh polish-transaction.sh; do
    install -m 0755 "$source/$name" "$bundle/$name"
done
install -m 0644 "$source/marble-mesa-egl-compat.spec" "$bundle/"
put 0644 systemd/marble-power/marble-cpu-governor.service etc/systemd/system/marble-cpu-governor.service
put 0755 "$source/cpu-governor" usr/libexec/marble-power/cpu-governor
put 0644 "$modem_units/marble-efs-shadow.service" etc/systemd/system/marble-efs-shadow.service
put 0644 "$modem_units/marble-modem-prepare-efs-shadow.conf" etc/systemd/system/marble-modem-prepare.service.d/95-marble-efs-shadow.conf
put 0644 "$modem_units/marble-radio-hal-boot.conf" etc/systemd/system/marble-radio-hal.service.d/95-marble-boot.conf
put 0755 "$modem/efs-shadow" usr/libexec/marble-modem/efs-shadow
put 0755 "$modem/seed-modem-rfs" usr/libexec/marble-modem/seed-modem-rfs
put 0644 "$modem/volte/ofono-main.conf" etc/ofono/main.conf
put 0644 device/peripherals/bluetooth/config/95-marble-peripherals.conf etc/modules-load.d/95-marble-peripherals.conf
put 0644 "$module" lib/modules/5.10.245-gki-g992742f9cdcc/extra/marble/ir-spi.ko
put 0644 "$source/80-marble-ir.rules" etc/udev/rules.d/80-marble-ir.rules

cd "$bundle"
{
    printf '%s\n' install-polish.sh rollback-polish.sh polish-transaction.sh marble-mesa-egl-compat.spec
    find payload -type f
    [ ! -f README.md ] || printf '%s\n' README.md
    [ ! -d rpms ] || find rpms -type f
} | LC_ALL=C sort | while IFS= read -r file; do sha256sum "$file"; done > SHA256SUMS
