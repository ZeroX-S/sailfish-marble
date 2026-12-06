# Marble HAP520 FIFO update

Target the Stage 1A Sailfish OS 5.3.0.22 root filesystem with kernel `5.10.245-gki-g992742f9cdcc`.

- Validate the package with `sha256sum -c SHA256SUMS`.
- Run `sudo ./install.sh apply` to install the six payload files. An optional second argument points to an unpacked offline root filesystem. The script checks the exact original module and plugin before replacing them and runs depmod against the selected root.
- Reboot the test target before validating cold-boot behavior. As `defaultuser`, run `marble-haptics-verify` to submit the direct and D-Bus suites, or select `--direct` or `--ngfd`. Use a quiet interval with touch feedback and vibrating alerts enabled. Record felt motion separately from the command and evdev results.
- Run `sudo ./install.sh rollback` against the same root and reboot to restore the checksummed original module and plugin. The script also removes the four added files.
- For Stage 4, replace the module under its current owner `droid-hal-marble-kernel-modules` and stage the other five payload files in `adaptation-marble-haptics`. Keep the stock plugin in `/usr/lib64/ngf` under its existing RPM owner. The targeted rule in `/etc/udev/rules.d` grants `defaultuser` access on Sailfish’s udev and preserves the existing Marble permission mode.
- The in-tree source and QEMU fixture live under `device/peripherals/haptics/`.
