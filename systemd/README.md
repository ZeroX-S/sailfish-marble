# Marble persistent-boot systemd integration

For the persistent Sailfish OS 5.3.0.22 build, use the standard system and user tree in [marble-std-v1](marble-std-v1/) and its [adaptation source](../device/marble-std-v1/README.md). The units below document the earlier bring-up path.

These units replace the Phase-2 session-wide launcher with normal systemd ownership. Install them into the persistent Sailfish root after the root image has been assembled. The runtime adaptation executables and bundles must also be installed at the paths referenced below.

## Ordering

`marble-base.target` pulls in D-Bus, logind, udev, USB ECM SSH, WLAN preparation, battery/ADSP setup, WLAN services, HAL mounts, and display setup. The target wants optional adaptation services so a failure is visible on that unit without systemd treating it as a failure to start the whole target.

`marble-wlan-prepare.service` runs `/usr/local/libexec/marble-native-wlan --prepare` before either battery/ADSP or the WLAN daemon. CNSS must be registered before ADSP opens `pcie_drv`; that event is not replayed. `marble-battery.service` therefore has both `Requires=` and `After=` on WLAN preparation. `marble-wlan.service` starts after D-Bus and preparation; its existing helper owns `wpa_supplicant` and ConnMan and selects the PCI WLAN interface (expected `wlp1s0`). USB ECM remains independently configured by the boot environment.

`marble-hal-mounts.service` runs before local-fs completion and owns the read-only `system_b`, `vendor_b`, and `system_ext_b` maps and mounts at `/mnt/marble-hal`. Its helper checks `_b`, the `super` PARTNAME and baseline prefix digest, then checks the expected HAL content before reporting ready. Services that execute or load HAL content should declare `RequiresMountsFor=/mnt/marble-hal/system /mnt/marble-hal/vendor /mnt/marble-hal/system_ext` and order after `marble-hal-mounts.service`. The display setup unit requires these mounts. systemd calls the helper's `stop` action at shutdown to unmount and remove maps in reverse order.

The standalone SSH unit listens on USB ECM address `192.168.231.1`, port `2222`, and disables password and root-password authentication. Provision authorized keys and a persistent host key through the image's normal account/key management before enabling access.

## Install and enable

From the repository root, copy the service units to `/etc/systemd/system/`, the logind drop-in to `/etc/systemd/logind.conf.d/90-marble-logind.conf`, and the D-Bus policy to `/etc/dbus-1/system.d/90-marble-dbus.conf`. Install `marble-hal-mounts` as `/usr/local/libexec/marble-hal-mounts` mode `0755`. Ensure the Sailfish packages provide `dropbear`, `wpa_supplicant`, ConnMan, `dmsetup`, and the referenced Marble helpers.

Then enable the target and refresh D-Bus/logind configuration:

```sh
systemctl daemon-reload
systemctl enable marble-base.target
systemctl restart dbus.service systemd-logind.service
```

Enablement of `marble-base.target` is the persistent boot switch. The target wants the HAL mounts and display setup directly. Check the actual installed binary and bundle paths in the built root before first boot, since the current `netboot-*` helper names still describe their packaging origin.

## Validation

Run `systemd-analyze verify` on the installed unit files on a host with systemd, and `xmllint --noout` on the D-Bus policy. Do not test these units on the handset until the separate Phase-2 deployment gates and rollback preparation in `work/reports/design-persistence-boot.md` are complete.
