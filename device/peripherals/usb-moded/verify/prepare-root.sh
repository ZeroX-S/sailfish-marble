#!/bin/bash
# Run in the task-owned Lima workspace after extracting the pinned rootfs.
set -euo pipefail
variant=${1:-normal}
case "$variant" in normal|startup-failure|unconfirmed-trial) ;; *) exit 2 ;; esac
cd /var/lib/marble-hadk/build-p10-usb-moded
root=$PWD/root
bundle=$PWD/staging/bundle
scripts=$PWD/staging/verify
q=$root/var/lib/marble-usb-qemu
units=$root/etc/systemd/system

snapshot() {
    local path
    while IFS= read -r path; do
        if [ -L "$root/$path" ]; then
            printf '%s %s\n' "$path" "$(readlink "$root/$path")"
        elif [ -f "$root/$path" ]; then
            stat -c '%a %u:%g' "$root/$path"
            sha256sum "$root/$path"
        else
            printf '%s absent\n' "$path"
        fi
    done < <(cat "$bundle/payload.list"; printf '%s\n' etc/marble-usb-moded/{enabled,confirmed} {etc,var/lib}/usb-moded/usb-moded.ini)
}

if [ ! -d "$root/var/lib/marble-usb-moded-v1" ]; then
    snapshot > before
    "$bundle/install.sh" --dry-run --root "$root"
    snapshot > after-dry-run
    diff -u before after-dry-run
    "$bundle/install.sh" --install --root "$root"
    "$bundle/install.sh" --rollback --root "$root"
    snapshot > after-rollback
    diff -u before after-rollback
    "$bundle/install.sh" --install --root "$root"
    echo MARBLE_USB_OFFLINE_INSTALL_ROLLBACK_PASS
fi
install -d "$q/helpers" "$q/ssh-lib" "$root/root/.ssh" "$root/etc/udev/rules.d"
install -m 0755 "$scripts"/{fixture,guest,dhcp-client}.sh "$q/"
install -m 0755 "$scripts/helpers/systemctl-user" "$q/helpers/"
install -m 0644 "$scripts/fixture.service" "$units/marble-usb-qemu-fixture.service"
install -m 0644 "$scripts/guest.service" "$units/marble-usb-qemu-guest.service"
ln -sfn ../marble-usb-qemu-fixture.service "$units/sysinit.target.wants/"
ln -sfn ../marble-usb-qemu-guest.service "$units/multi-user.target.wants/"
sed -i 's/^udc=a600000.dwc3$/udc=dummy_udc.0/' "$root/usr/local/libexec/marble-usb-ecm-setup"
cat > "$root/etc/usb-moded/99-qemu-udc.ini" <<'CFG'
[configfs]
gadget_udc_device = dummy_udc.0
[udev]
path = /sys/class/udc/dummy_udc.0
subsystem = udc
CFG
cat > "$units/usb-moded.service.d/99-qemu-udc.conf" <<'CFG'
[Service]
Environment=MARBLE_USB_MODED_UDC=dummy_udc.0
Environment=USB_MODED_ARGS=-D
CFG
for service in marble-usb-developer-ssh marble-usb-developer-dhcp marble-usb-ecm marble-usb-ecm-fallback marble-usb-moded-trial; do
    mkdir -p "$units/$service.service.d"
    printf '[Service]\nEnvironment=MARBLE_USB_MODED_UDC=dummy_udc.0\n' > "$units/$service.service.d/99-qemu-udc.conf"
done
printf '%s\n' "$variant" > "$q/variant"
rm -f "$units/marble-usb-moded-trial.timer.d/99-qemu-trial.conf"
install -m 0755 "$bundle/payload/usr/local/libexec/marble-usb-controller" "$root/usr/local/libexec/marble-usb-controller"
case "$variant" in
    startup-failure)
        # Abort after production prepare, before usb_moded can claim its bus name.
        printf 'ExecStartPre=/bin/false\n' >> "$units/usb-moded.service.d/99-qemu-udc.conf"
        ;;
    unconfirmed-trial)
        mkdir -p "$units/marble-usb-moded-trial.timer.d"
        printf '[Timer]\nOnActiveSec=\nOnActiveSec=12s\n' > "$units/marble-usb-moded-trial.timer.d/99-qemu-trial.conf"
        # Audit mkdir/mapping with the ECM function initially absent in stock init.
        sed -i '0,/ "\$gadget\/functions\/ecm.usb0"$/s///' "$root/usr/local/libexec/marble-usb-controller"
        sed -i '0,/^    set_ecm_mac$/s///' "$root/usr/local/libexec/marble-usb-controller"
        ;;
esac
cat > "$root/etc/usb-moded/dyn-modes/connection_sharing.ini" <<'CFG'
# The QEMU mode tests function mapping independently of ConnMan and NAT.
[mode]
name = connection_sharing
module = none
[options]
sysfs_value = rndis
idProduct = 0A04
CFG
cat > "$root/etc/udev/rules.d/99-qemu-usb-power.rules" <<'RULE'
SUBSYSTEM=="udc", KERNEL=="dummy_udc.0", ENV{POWER_SUPPLY_ONLINE}="0", ENV{POWER_SUPPLY_TYPE}="USB"
SUBSYSTEM=="udc", KERNEL=="dummy_udc.0", TEST=="/run/marble-usb-cable", ENV{POWER_SUPPLY_ONLINE}="1"
RULE

if [ ! -s "$q/client-key" ]; then
    ssh-keygen -q -t ed25519 -N '' -f "$q/client-key"
fi
chmod 0700 "$root/root/.ssh"
install -m 0600 "$q/client-key.pub" "$root/root/.ssh/authorized_keys"
install -m 0755 /usr/bin/ssh "$q/ssh"
ldd /usr/bin/ssh | awk '{for (i=1;i<=NF;i++) if ($i ~ /^\/lib\//) print $i}' |
    xargs -r -I LIB cp -L LIB "$q/ssh-lib/"
gcc -Wall -Wextra -Werror -O2 "$scripts/login-seat.c" \
    -L"$root/usr/lib64" -l:libsystemd.so.0 -o "$q/login-seat"
gcc -Wall -Wextra -Werror -O2 -static "$scripts/socket-probe.c" -o "$q/socket-probe"
truncate -s 1536M root.img
mkfs.ext4 -q -F -m 0 -O '^orphan_file,^metadata_csum_seed' -d "$root" root.img
