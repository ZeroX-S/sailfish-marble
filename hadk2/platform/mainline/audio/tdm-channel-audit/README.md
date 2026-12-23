# Marble speaker output on native10

This build keeps the native9 PCM correction, paired clock requests, two music slots, amplifier profiles and volume policy. It changes SET_CFG for the exact r56 media sink on graph 56, IID 0x6061. The active data line is shared by both channels. Its selection is independent of the slot mask. The V9 calibration defaults cannot establish which line the DSP selected previously.

## Reproduction

The first command runs on the host against the archived ARM64 ACDB environment. The second reads the exact V9 and r56 audio packages with bsdtar. Keep the r56 package under the original release's live/rpm directory so the audited widget reader is available.

~~~sh
bash capture-acdb.sh > v9-media.raw
python3 audit-media.py v9-media.raw "$V9_RPM" "$R56_RPM" > media-map.json
~~~

On the ARM64 builder use the clean 7.2.8 sources, r56 release and LLVM 19. Preserve the sibling v9-shmem directory and copy the audited media-map.json to the builder. Supply unused build and package output directories.

~~~sh
bash build-dsp.sh "$RELEASE" "$BUILD" "$LINUX"
CC=gcc python3 verify-endpoint.py "$BUILD" media-map.json
bash build-rpm.sh "$NATIVE9_RPM" "$BUILD" "$MODULES_LOAD" media-map.json "$OUT"
~~~

The tests compile the actual stereo mapping, MFC and TDM functions against an in-memory transport, including rollback, nonmatching graphs, parameter changes during a request, allocation failure and send failure. The old and new core share identical SHMEM and MFC functions. The build checks the previous RPM's sections, loader order, required modules and file metadata. It never interacts with a sound device.

## Device behavior

The root-only module parameter `/sys/module/snd_q6apm/parameters/marble_tdm_endpoint` is sampled once during each matching media SET_CFG. Changes affect the next backend setup. The parameter resets to 2 on module load. Keep changes to periods when media, capture and calls are idle. Never unload the running card to switch versions.

| Value | TDM fields in bytes | Explicit lane | Slots |
| --- | --- | --- | --- |
| 0 | 32, 16 | Omitted, identical native9 packet | 0 and 1 |
| 1 | 28, 12 | Omitted | 0 and 1 |
| 2 | 28, 4, 12 | Mask 2, data line 1 | 0 and 1 |

The clock vote and sink clock attribute stay at 4. The `marble_tdm_media` log records the mode, explicit lane parameter (0 if omitted), slot mask, padded payload size and DSP response. Successful configuration cannot certify acoustic output.

The pinned worker checks the previous RPM and current boot before any change. Its check operation verifies the forward transaction. Installation retains five modules, compares the package inventory and tests downgrade to native9. A persistent rollback needs the exact previous package and another approved ordinary boot. The worker does not restart services or reboot. Use check-live.sh after a natural speaker setup and check-app-log.sh to read metadata from a user-initiated test. Neither starts a player or microphone.

[Device and calibration report](../../../../../../work/marble-mainline/audio-right-path-20261218/RESULT.md)
