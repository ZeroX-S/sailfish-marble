# Wave 18B · Marble evdev isolation

Wave 18B passed on Sailfish OS 5.3.0.26 and `7.2.8-marble-hadk2`. All five RPMs installed in one transaction. Lipstick held the three expected input event FDs. Neither tested Wayland app opened an input event FD. Fingerterm passed after reboot through both the generic invoker and the desktop entry via GIO.

## Build and install

| Installed RPM | SHA-256 | Live and post-reboot `rpm -V` |
|---|---|---|
| `adaptation-marble-hadk2-dualboot-0.1-11.aarch64.rpm` | `1163f34d669c69045de0cfd02b02e7d1a63909bcf9539c3c6ff6f92e3de1259a` | Clean |
| `adaptation-marble-halium-cover-alpha-0.1-56.11.aarch64.rpm` | `98db1deb86e09bffc8846ae1b9ff70a79b60e6a2b8c4e57594e7ff6d1072b8f9` | Clean |
| `adaptation-marble-halium-hwc2-session-0.1-57.aarch64.rpm` | `4c64e73fcccfcd6243e981902e3570203b74e31b10a214c92de0d15a8d8ffc05` | Clean |
| `adaptation-marble-halium-official-std-0.1-20.aarch64.rpm` | `12ebd73d11e521961be3ff453d418a14b8602dc181c80dcf18c0f9aa2e2db55c` | SSU static board-map mtime only |
| `adaptation-marble-volume-keys-0.1-5.aarch64.rpm` | `317777c6ae60e30b9e43ca3bd580463a438df773bdffd011be7e96f70ce8b035` | Clean |

The final `rpm --test -Uvh` passed with zero dependency errors. The HWC2 session and official-std packages carry compatibility provides for releases 56 and 19 to satisfy exact dependencies in existing Marble add-ons. The five transferred RPM digests matched on the phone.

`rpm -V` was clean for all Wave 18B payload files. Stock SSU refreshed the mtime of `/usr/share/ssu/board-mappings.d/10-marble.ini` through its normal RPM trigger. The board map digest and other metadata matched, and `rpm -V --nomtime adaptation-marble-halium-official-std` passed. Installing the session RPM restored the baseline missing development-target symlink.

The cover-alpha plugin was compiled in Lima with `nice -n 15 make -j1` using the release-matched Sailfish Qt 5.6.3 tools, headers and libraries. The rebuilt aarch64 ELF matched the original Qt plugin metadata, ordered dynamic dependencies and symbol-version requirements. Both Qt factory entry points are present. The RPMs were assembled on macOS to retain the baseline bridge symlink's stored mode. The volume-key sources were synchronized in their existing untracked directory and the scoped `git diff --check` passed. Stock `libcontentaction-qt5-0.4.13-1.13.3.jolla.aarch64` remained installed.

## Phone verification

| Check | Before reboot, after upgrade | After reboot |
|---|---|---|
| Boot ID | `dfe80049-62eb-4ec5-9a99-360ae08feab7` | `9cbaad84-afc8-406f-b800-3231f84e926b`, observed over SSH at 91 seconds |
| Kernel | `7.2.8-marble-hadk2` | `7.2.8-marble-hadk2` |
| Runtime drop-in | The RPM transaction regenerated the shared unit via the packaged helper. The legacy volume drop-in was removed. | Packaged generator emitted the boot-local unit with the same command. The legacy volume drop-in stayed absent. |
| Lipstick | `active/running` after a 9-second restart. PID 53262 had the exact command below, event1/event2/event3, one `QEvdevTouchScre` thread, the cover-alpha mapping and zero relevant journal errors. | PID 14587 `active/running`, exact command below, event1/event2/event3, one `QEvdevTouchScre` thread and cover-alpha mapped. Zero relevant errors in 19 PID-scoped journal lines. |
| Lipstick environment | `QT_QPA_GENERIC_PLUGINS=marblecoveralpha`, both platforms `hwcomposer`, all four HWC and geometry settings present, zero evdev variables and zero `LIPSTICK_OPTIONS`. | Same observed environment, with neither evdev plugin token present. |
| Fingerterm | Generic invoker launched PID 53356 with both platforms `wayland` and `QT_QPA_GENERIC_PLUGINS=marblecoveralpha`. Zero evdev settings, zero input event FDs and zero touch threads. Cover-alpha mapped and `Using Wayland-EGL` logged. The test app exited. | Generic invoker PID 18115 and GIO desktop launch PID 20150 both inherited `marblecoveralpha`, used Wayland-EGL, and had zero evdev environment matches, zero input event FDs and zero touch threads. Both exited after testing. |
| Other unsandboxed generic app | MeDroid's `sailfish-qml` PID 54061 passed the same evdev, cover-alpha and Wayland-EGL checks. The test processes were closed. | Live app check passed before reboot |
| `SYS_FAILED` / `USER_FAILED` | Outside the live restart probe | `SYS_FAILED=0`, `USER_FAILED=0` |
| Camera, audio prepare, fastwake | All three services active at baseline. | All three services active. Camera reported `imx355,s5k3p9sp04,ov64b40` and `dw9768=suspended`. Fastwake reported `[s2idle] deep` and magic-packet WoWLAN. |
| Wakelocks and cleanup | Removed the Wave 18 backup, journal, RPM staging and Qt download cache. Released `marble-evdev-fix`. Only `mce_display_on` was held when reboot was requested. | Wave 18 staging absent. Zero temporary locks and zero test apps running. The normal `mce_display_on` lock was present. |

```text
/usr/bin/lipstick --wayland-socket-name /run/display/wayland-0 --systemd -plugin evdevtouch:/dev/input/event2 -plugin evdevkeyboard:/dev/input/marble-voldown:/dev/input/marble-volup:keymap=/usr/share/marble-volume-keys/volume.qmap:grab=0:repeat-delay=0:repeat-rate=0:disable-zap
```

SSH briefly timed out after the first read of the new boot ID. Access recovered on that same boot and all checks above were completed. Fingerterm has no MIME registration for `xdg-open`, and the phone has no ContentAction CLI. `gio launch /usr/share/applications/fingerterm.desktop` exercised the desktop entry as the additional launch path. The generator reproduced the live unit byte-for-byte and rejected four malformed touch arguments without altering its output.

## v7 release bundle

Synced all five installed RPMs into `release-official-lvm2-hadk2-v7-20261221/rpms/`. The old dualboot release 10 RPM was removed, and the kernel RPM and all existing images and patches retained their checksums. Updated `README-FLASH-AND-VERIFY.md` with the coordinated upgrade and live checks. Regenerated `SHA256SUMS`. The command `shasum -a 256 -c SHA256SUMS` passed **12/12** entries. All Lima VMs showed `Stopped`, and the task's VM build directory and phone staging were removed.

Evidence and sources are in [wave18b-evdev-isolation](wave18b-evdev-isolation/).
