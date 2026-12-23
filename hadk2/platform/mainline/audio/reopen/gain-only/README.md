# Independent volume experiment

This patch is against the released native10 codec. It is separate from the top-input comparison and is not in the native11 RPM. Forced profile reloads can replace both the ALSA target and the ramp endpoint, including a target written while the device was idle. A failed write during playback can also leave the two cached values inconsistent.

The isolated patch remembers successful control writes for the current profile, restores the target on forced reload and commits the active target only after the hardware write succeeds. The fixture covers both chips, three profiles and eight settings per profile. It checks idle writes, two starts, a live update and a simulated failed live update. These are driver-level checks. In particular, the setting 0 refers to the ALSA control, not the App volume slider. No sound or microphone is required.

~~~sh
CC=clang python3 ../replay-gain.py "$FIXTURE" "$NATIVE10_CODEC"
CC=clang python3 ../replay-gain.py "$FIXTURE" "$GAIN_ONLY_CODEC"
~~~

The fixture emulates register memory and selected hardware status, without measuring real audio gain. Route switching, policy interaction and acoustic behavior require separate verification before deployment.
