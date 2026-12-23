# Marble camera unified rear zoom

Jolla Camera `1.3.19-1.13.1.jolla.marble4` presents one rear zoom readout.
Pinching covers logical 0.6×–4× and automatically selects main camera `0` or
ultrawide camera `2`. The existing camera backend applies the digital crop to
preview, still capture and video. This module changes five QML files; the
application binary, plugin, launchers, permissions and original dependencies
are preserved.

The controller uses 0.98× / 1.02× switch thresholds to prevent lens thrashing,
retains the newest pinch target through an asynchronous camera reload, and
reapplies the crop after activation. It also preserves the rear target across
front-camera and Cover transitions. The device-change handler classifies the
explicit new device ID: dependent QML bindings can still contain the old
value during its notification. The settle path has an eight-second retry bound.

During an active recording the physical sensor stays fixed. Main-camera video
supports 1×–4×; ultrawide video supports 0.6×–2.4×. A request below/above those
limits clamps to the current sensor's range. Preview and photo mode permit
automatic lens changes. This is automatic lens selection and digital crop,
without optical blending between cameras. VF56.9.7 retains its existing
frame hold, warm-up, crossfade, and the user's 180° correction on both rears.

Wave11H adds native main-camera continuous/touch AF through the separate
GT9764 lens subdevice. The UI waits for native focus controls to become ready
before committing the touch point and trigger, and includes the rear preview's
180-degree correction in the inverse point transform and focus-ring geometry.
The front and ultrawide cameras retain their fixed-focus capabilities.
See the [native lens/HAL implementation](../../mainline/camera-autofocus/README.md)
and [current physical evidence](../../../../../work/marble-mainline/release-official-lvm2-v5/FINAL-VERIFICATION-REPORT.md).

Focus controls live on the lens subdevice; enumerating the raw sensor nodes
alone does not establish whether a movable lens exists. Acceptance requires a
measured contrast sweep, a matching trigger/completion ID and independent DAC
readback rather than a focus box alone.

## Packaging and replay

Run `build-rpms.sh SNAPSHOT_DIR OUTPUT_DIR` in the native Linux packaging VM.
`SNAPSHOT_DIR` contains `base-payload.tar.gz` and the six `base-*.txt` metadata
files. The input is a 65-path snapshot taken only after `rpm -V jolla-camera`
was empty. Its pinned tarball SHA-256 is
`01f05441a58631612a167907336723f51113ad07ea807f25433c91a65a729733`.
`make-package-spec.py` checks every original regular-file digest and requires
that exactly the five intended QML files differ. The original requirements,
postinstall script and file attributes are carried into the new RPM.

The new package also provides the original `jolla-camera =
1.3.19-1.13.1.jolla` binary capability because camera adaptation 56.5 pins it.
Its installed NEVRA explicitly identifies the Marble UI build. This does not
require changing that adaptation package or bypassing dependency checks.

The second generated RPM is a reconstructed rollback with the original NEVRA.
Its owned payload bytes match the verified installed original. It is not an
original signed vendor RPM or a bit-for-bit copy of the missing vendor RPM.
For recovery, verify the recorded artifact SHA-256, close the verified Camera
process, stop only its media booster, then use `rpm -Uvh --oldpackage` on this
rollback RPM and relaunch through normal D-Bus activation. Run `rpm -V` after
either install. The device retains the tested package and rollback RPM under
`/var/lib/adaptation-marble-halium-camera-ui/wave11g`.

## Physical regression probes

`tests/goodix-input.c` validates the actual Goodix event device and coordinate
ranges before injecting touches. Its `pinch START_SPAN END_SPAN DELAY_MS`
operation keeps two physical input contacts active through a lens reload.
The shell probes expect a boot-pinned transaction wrapper to provide `$PROBE`:

- `pinch-crossing.sh`: a shrinking gesture selects ultrawide at 0.6×; one
  expanding gesture crosses back to main and reaches 4×. It requires fresh
  QML switch markers, the persisted device ID, and applied digital zoom.
- `front-flip.sh`: front-camera presentation remains mirrored with no rear
  correction; returning to the rear restores the 4× target.
- `cover-zoom-lifecycle.sh`: two physical edge-swipe Cover cycles preserve
  the process start time, lens and zoom, with fresh renderer generations.
- `focus-controls.c`: read-only focus-control enumeration on sensor nodes.

The Wave11G evidence also includes fresh 4× main and 0.6× wide JPEGs and an
H.264/AAC recording whose physical pinch changes main zoom from 4× to 1×
without switching sensors. Temporary phone media is removed after transfer;
only metrics and transaction logs enter the release archive.
