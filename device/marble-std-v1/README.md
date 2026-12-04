# Marble standard Sailfish adaptation

`marble-std-v1` updates a proper-v1 Sailfish OS 5.3.0.22 root for the paired
`boot-cust-std-v3.img`. On Marble the boot image mounts the unique GPT partition
named `cust` at `/dev/sda31`. The installer updates the supplied Sailfish tree
and does not operate on block devices. Normal boot goes through the stock
`default.target` and `graphical.target`.

Run `./install-marble-std.sh` as root on the running persistent Marble root or
`./install-marble-std.sh --root DIRECTORY` as root in AArch64 Linux against a
mounted copy. Keep the whole pack together, including its symlinks. The installer
verifies its manifest and the fixed QCA6490 module, copies saved Wi-Fi profiles
into the stock ConnMan storage, and activates the changes at the next boot.
Stock profiles keep precedence for already-saved credentials. The legacy
credential store stays available for recovery. Restore a matching pre-install
root backup with either rollback boot image.

The installer selects the stock `z1.75` icon directory when the corresponding
icon package is present. If it is absent, the installed `z1.0` icons remain
available at the 1.75 interface ratio. The packaged Browser booster, the Jolla
applications and their Chinese UI catalogs are provided by their Sailfish RPMs
when installed. The pack includes the target-generated UTF-8 locale data and
preserves the language already selected in Settings.

In the source tree, `device/marble-std-v1` owns configuration and hardware
helpers, `systemd/marble-std-v1` mirrors the system and user unit trees, and
`boot/pack-marble-std-v3.py` reproduces the boot image from its pinned v2 input.
`stage-pack.py` combines those sources with the validated P0 Pack v2 payload,
extracted proper-v1 module, firmware and graphics assets, and the Linux-built
locale and kernel index inputs.
