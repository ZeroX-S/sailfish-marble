#!/bin/sh
set -eu
finish() {
    rc=$?
    printf 'volte_unit_verify_rc=%s\n' "$rc"
    /qemu-poweroff
}
trap finish 0

systemctl --version | head -1
for unit in marble-radio-hal.service marble-radio-properties.service ofono.service marble-volte-trial.service; do
    systemctl show "$unit" -p LoadState -p FragmentPath -p DropInPaths -p After -p BindReadOnlyPaths -p BindPaths
    test "$(systemctl show "$unit" -p LoadState)" = LoadState=loaded
done
systemctl cat marble-radio-hal.service | grep -Fx 'BindReadOnlyPaths=/usr/share/marble-volte-v1/hidl-services:/usr/libexec/marble-modem/hidl-services'
systemctl cat marble-radio-properties.service | grep -Fx 'BindReadOnlyPaths=/usr/libexec/marble-volte-v1/radio-properties-ims:/usr/libexec/marble-modem/radio-properties'
systemctl cat ofono.service | grep -Fx 'BindPaths=/run/marble-p3-hal/binderfs/binder:/dev/binder'
test "$(systemctl is-enabled marble-volte-trial.service || :)" = static
test "$(systemctl show marble-volte-trial.service -p ActiveState)" = ActiveState=inactive
journalctl -b --no-pager -o cat > /run/volte-unit-journal
if grep -E 'Unknown lvalue.*Bind(Paths|ReadOnlyPaths)' /run/volte-unit-journal; then
    exit 1
fi
