# Marble boot feedback

Release 3 is installed and physically accepted on 2026-12-17. A later real
boot regressed to a black startup interval: the Release 2 report exited after
36 ms with `mce-display-not-ready`, and MCE restarted during early boot. The
old code entered its wait loop only when both initial MCE requests succeeded.
Release 3 retries unsuccessful requests and binds each ON/pause/status sequence
to one unique MCE bus owner. It abandons the attempt if Android or the desktop
starts, handles disconnected buses, and bounds every initial RPC by the shared
ten-second startup budget. The MCE phase lasts at most three seconds; the
unchanged systemd unit retains its twelve-second start timeout. Native modeset
ioctls remain subject to that service timeout. Failure releases resources and
notifies systemd to continue boot.

The actual wait helper passes 23 model fault groups under ASan/UBSan, plus seven
real `sd-bus`/private `dbus-daemon`/Gio peer cases, including a process restart
during a request and an unresponsive MCE. The original state/native tests pass;
all four rendered previews match Release 2 byte for byte. Run the optional real
IPC suite on Linux by compiling `test-readiness-ipc.c` with `-ldl -lm`, then
passing that client path to `test-readiness-ipc.py` with system Python/Gio.

The authorized offline root repair skipped new backups at the user’s request.
Full post-repair and post-install checks returned zero. The actual R3 boot
confirmed initial scanout at 3.568 seconds, 80 lit samples, all five stages and
foreign-desktop framebuffer handoff. The user confirmed the animation and stage
text, then a normal desktop. Root errors are zero, SSH is active and the OLED
automatically turned off. MCE was ready on the first attempt in this boot;
transient retry cases remain independently qualified by the tests above.
See the [actual result](../../../../../work/marble-mainline/boot-feedback-regression-20261217/ACTUAL-R3-RESULT.md).
Root metadata journaling and an initrd pre-mount check remain follow-up work.

Release 2 adds an early native DRM/KMS startup view with real systemd stages,
elapsed time and a named failure or timeout. The optional service observes boot;
the existing graphical, audio and slot-success services retain their behavior.
It exits after the real Wayland socket and `display.service` are ready, the CRTC is active, and a foreign desktop framebuffer has replaced its own framebuffer on every plane.

The visual direction follows Pixel and Material: a neutral dark surface, Google
Sans with Noto Sans SC, a muted blue rounded indeterminate indicator, and short
Chinese stage text. Waiting time is unknown, so movement indicates activity while
the caption reflects actual completed services. A failed service produces a plain
language reason; its exact systemd unit name stays in the journal. The indicator
updates at 20 fps; only its small framebuffer band is rewritten between one-second
status updates. The font subset is baked into the executable.

References: [Material progress guidance](https://developer.android.com/develop/ui/compose/components/progress),
[Material motion](https://m3.material.io/styles/motion),
[Google Sans](https://github.com/googlefonts/googlesans), and
[Google's typeface background](https://design.google/library/google-sans-flex-font).
Font source blob IDs and SHA-256 values are in `font-sources.json`; redistribution
licenses are in `FONT-LICENSE.txt`. `make-font.py` regenerates the committed atlas
from those fonts using Pillow.

Build on aarch64 Linux with `bash build-rpm.sh OUTPUT`. The package installs three
regular files: the executable, its optional system unit, and the font licenses.
Its scriptlets reload unit metadata and enable the new unit, without starting it.
The system unit starts at the next boot. Removing this package disables its unit.

`boot-feedback --observe` reads the actual framebuffer geometry and service
states. It makes no display or MCE requests. `--run` also returns before display
writes when the real desktop socket already exists. `--preview OUTPUT.ppm
progress|slow|failure|timeout [FRAME]` exports the same software renderer without
accessing the phone's display. Frames are numbered at 20 fps.

Release 1 passed warning-clean compilation, state contracts, renderer
AddressSanitizer/UndefinedBehaviorSanitizer checks, an actual-phone read-only
preflight, an RPM install dry run, and the installed systemd 238 graph parser.
The graph test uses an unprivileged private mount namespace and substitutes
`/bin/true` for the uninstalled candidate executable; it executes no service.
Its first physical boot test failed: the phone reached the real desktop, but the user saw no boot picture. The optional service was disabled. The fbdev mode ioctl returned no usable scanout proof.

Release 2 replaces that presentation path with a DRM dumb buffer and a confirmed owned active plane. It drops DRM master immediately after committing; Android never waits on a retained master. The notify service releases its bounded startup barrier only after the initial display attempt. MCE readiness precedes the one initial modeset. A result file at `/run/marble-boot-feedback-result` retains early facts even when early journal messages are lost. Native contract tests cover refusal of a foreign master, actual owned-frame requirements, master release, desktop-frame handoff and READY notification delivery. The installed systemd 238 graph check and package dry run passed. The phone also confirmed active desktop scanout through a read-only query after a bounded temporary wake, followed by restoration of the old off state. Release 2 passed its physical boot acceptance on 2026-12-16. The user saw the animation and stage text and reached the real system. The phone report verified initial scanout at about 3.59 seconds, 80 lit scanout samples, all five stages, and a foreign desktop framebuffer replacing the startup framebuffer. [Actual result](../../../../../work/marble-mainline/boot-feedback-20261216/ACTUAL-R2-RESULT.md).

This rootfs service starts after Linux and the root filesystem are available.
It cannot show firmware/bootloader failures or errors that prevent the display
driver from working. A failure screen requests a maximum of 60 seconds of display
time, then releases its MCE blanking pause. It never initiates a reboot or repairs
storage. The restored core, audio and startup-readiness packages retain their identities.
