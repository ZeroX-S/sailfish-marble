# Marble AudioReach PCM format correction

Candidate 9 backports [Linux commit 394e1d6](https://github.com/torvalds/linux/commit/394e1d6c5edeb9c48c7e550202c732763c061ccd) to the voice-capable 7.2.8 core. The V9 clock pair, AW88263S, PCM frontend, machine, mixer and topology are unchanged. Prior recordings of users' reports describe an intermittent problem across camera and media sounds. A length mismatch in every old request alone does not prove the cause of the intermittent hiss.

## Build on the ARM64 host

The release directory must contain Module.symvers, r56-linux.config and the pinned r56.6-voicecall source and kernel module. Use the exact 7.2.8 source with LLVM 19, the previous native8 RPM, and the original 40-line modules.load. Choose unused output directories.

~~~sh
bash build-dsp.sh "$RELEASE" "$BUILD" "$LINUX"
CC=gcc python3 verify-encoder.py "$BUILD" > "$TEST_RESULT"
bash build-rpm.sh "$NATIVE8_RPM" "$BUILD" "$MODULES_LOAD" "$OUTPUT"
~~~

The reference build remaps the compiler's __FILE__ prefix to the archived path. That permits exact code and read-only section comparison despite the private temporary directory. Build IDs and entire files are checked separately. The differential tests replace only transport and allocation, execute the real format-packing branches and compare the serialized field boundaries. The compressed format path is only an error-propagation fixture.

The install worker is specific to the audited 8 → 9 pair. It checks rollback before committing, does not write a boot partition and never hot-unloads a live card. The next full module load must present the candidate build ID and the existing voice interface. The read-only check reports initial GET_SPF_STATE separately. The observer is a bounded, explicit metadata check during a manually started diagnostic run. It never reads PCM data, starts a player, or opens a microphone.

[Observed incident and qualification](../../../../../../work/marble-mainline/audio-app-recurrence-20261218/RESULT.md)
