# Marble volume buttons and Sailfish media levels

Sailfish OS 5.3.0.26, standard 20, native audio 8, volume package 0.1-5. The system uses MCE and the existing Lipstick VolumeControl. The input path adds only KEY_VOLUMEDOWN and KEY_VOLUMEUP. It preserves touch, does not change input permissions or claim exclusive key access, and leaves long-press and screenshot policy to Lipstick.

The HWC2 session generator reads `lipstick-evdevkeyboard.spec` and supplies the keyboard plugin through the Lipstick command line.

- The two udev symlinks match names and the exact single-key capabilities observed on this kernel. Use /lib/udev/rules.d on this image. The PMIC by-path alias contains colons that the Qt evdev parser treats as separators.
- The Qt 5 qmap covers only 114 and 115. A systemd user drop-in enables evdevkeyboard alongside evdevtouch. The RPM owns the drop-in directory with mode 0755, including when upgrading from a root-only directory.
- The user PulseAudio service keeps the official voicecall extension path. Its startup file derives from the exact stock revision, loading Nemo parameters before mainvolume and the Nemo stream-restore module. The drop-ins for D-Bus and voice are included explicitly to avoid a duplicate mainvolume. Reassess the includes if a later system image adds another .pa file.
- The media-role module maps music, media, video and game into the existing x-maemo group unless a client gave an explicit restoration ID. The prior Marble application match table supplies the fallback. Calls, alarms and system events keep their own roles. The V9 IHF tuning is for the handset speaker. Other outputs still need physical sign-off.

## Build and tests

Use the project's aarch64 Linux builder with the matching 5.3.0.26 resolver root and PulseAudio 17.0 headers. The input to build.sh is the original /etc/pulse/default.pa.

~~~sh
bash build.sh /path/to/default.pa /path/to/new-output
python3 verify-policy.py /path/to/private-pulse-result.log
~~~

Keep the matching official pulseaudio-modules-nemo-parameters RPM installed. The repository signature and SHA-256 chain is recorded in the [run directory](../../../../../work/marble-mainline/usable-20261218/keys/official/verify.sig). Do not enable a partial configuration that leaves the mainvolume proxy uninitialized.

The exact input handlers can be reviewed in [Lipstick 0.39.7](https://github.com/sailfishos/lipstick/blob/8ffd04864d2a4a767fe1638e367576c191fdc741/src/volume/volumecontrol.cpp) and the [Nemo 14.2.33 stream restore implementation](https://github.com/sailfishos/pulseaudio-modules-nemo/blob/fd90d3418229ee60816e8a6c91f2644f7d0d5131/src/stream-restore-nemo/module-stream-restore-nemo.c).

The private Qt test uses a minimal application with two FIFO inputs. The private sound test has an isolated D-Bus session, temporary state and only a null output. It does not require or access the real microphone or speaker. The live check reads actual input descriptors, loaded modules and the volume API. Hardware key behavior requires separate validation under the real desktop.
