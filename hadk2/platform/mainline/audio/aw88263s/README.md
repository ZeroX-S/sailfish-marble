# Native AW88263S register correction

The Marble amplifiers identify as `0x2032` (AW88263S). The r56 driver accepted
that ID but continued using several AW88261 (`0x2113`) register definitions.
The register maps differ. This correction selects the proper fields for 0x2032
and preserves the AW88261 path.

| Operation | r56 access on 0x2032 | Correct 0x2032 access |
| --- | --- | --- |
| Volume | SYSCTRL2 `0x05[9:0]` | `0x05[15:6]` |
| Hardware mute | SYSCTRL `0x04[8]` (INTN) | `0x05[4]` |
| Ultrasonic mute | `0x04[14]` (part of speaker gain) | No such control |
| I2S feedback TX | `0x13[6]` (read-only temperature) | `0x07[0]` |
| Calibration input | AW88261 split efuses | Signed 10-bit trims at `0x7a` and `0x78` |
| Calibration output | `0x50` (VSNCTRL1) | `0x56` (VTMCTRL3) |
| Boost force workaround | AW88261 efuse and boost sequence | Disabled for 0x2032 |

The reference is the board's Xiaomi audio-kernel source at commit
`eeab9528c72c99a6d54e8b5831f66f9f5bb329a7`, specifically
`asoc/codecs/aw882xx/src/aw882xx_init.c` (`aw_pid_2032_dev_init`, volume conversion)
and `inc/aw882xx_pid_2032_reg.h`. The ACF profiles and 96 kHz, four-slot,
32-bit TDM configuration are retained.

The old volume write could change DC cancellation, hardware mute and the
boost current limit while leaving most of the actual attenuation field
unchanged. With the captured Music profile's control bits `0x29`, the unchanged
UCM control value 330 (intended attenuation 7.5 dB) now produces `0x1329`.
Shutdown produces `0xf039`, including the real hardware mute bit. This is an
encoding correction; it does not adjust the user volume setting.

Profile loading keeps 0x2032 hardware mute asserted, preserves the profile's
gain and INTN fields, writes calibration to the correct destination, and
propagates an I2C write failure instead of overwriting it with a successful
calibration result.

## Build and verification

`build-module.sh PREPARED_KERNEL R56_SOURCE OUTPUT` requires a native 7.2.8
kernel prepared with LLVM 19, the accepted kernel configuration and
`Module.symvers`. `R56_SOURCE` contains the original r56 `aw88261.c` and
`aw88261.h`; both hashes are checked before patching.

The build runs `validate-registers.py` against the actual patched functions.
The register bus tests cover known volume words, hardware mute, DC and current
limit preservation, gain preservation, TX address, signed calibration, profile
loading, I2C failure propagation and the original AW88261 behavior. The module
is built with `W=1`, then checked for version `r56.aw88263s1` and the accepted
7.2.8 vermagic.

`build-rpm.sh MODULE OUTPUT` creates
`adaptation-marble-native-aw88263s-0.1-1.aarch64.rpm`. It requires exactly the
accepted audio 56.6, voicecall 56.7 and standard 19 packages. Its private audio
preparation transaction verifies the original standard-19 helper, preserves
the four voice module overrides and loads the corrected amplifier module at
the original point in the module order. A modprobe blacklist prevents an
unverified old amplifier module from winning the boot-time autoload race.

The RPM owns only its new module/helper paths, one service drop-in and one
modprobe file. Installation reloads systemd metadata. It does not restart the
live sound card. An ordinary reboot activates the module; verify both
`/sys/module/snd_soc_aw88261/version` and the audio preparation result after a
fresh OS and changed boot-ID check. Existing kernel, boot images and amplifier
ACF files are preserved. Removing this package and rebooting returns to the
original preparation path.

## Current acceptance boundary

The first ordinary boot and live register checks passed on Sailfish 5.3.0.26,
kernel 7.2.8. Both amplifiers preserve DC cancellation, current limit and gain,
use the correct mute transitions and calibration, and generate no temperature
register writes. Playback still uses a 48 kHz S16_LE frontend and a 96 kHz
S32_LE speaker backend; both amplifiers report stable clocks and no I2S error.

The user's audible noise report remains under investigation. A successful
register test or error-free PCM trace is not an acoustic pass. The current
listening comparison has clean 80/500 ms synthesized tones and a noise report
on every stock keyboard cue. A matched 28.6 ms, matched-RMS comparison is used
to separate waveform-dependent behavior from short-stream and low-level
playback behavior. No sound asset, PulseAudio policy or user volume is changed
by this package.

The subsequent initialization/suspend/recovery candidate is documented in
[the lifecycle work](../lifecycle/README.md). It remains separate from the
release-1 device acceptance record above.
