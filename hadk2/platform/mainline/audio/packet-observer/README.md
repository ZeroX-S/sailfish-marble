# Temporary packet-control observer

This diagnostic does not change the audio policy or return values. It observes
`gpr_send_port_pkt` and `graph_callback` entries through standalone ftrace ops,
only decoding AudioReach WRITE V2 / WRITE DONE V2 control packets. It copies
headers and control payloads with no-fault reads; it never dereferences the
shared PCM address. Physical addresses become salted, per-load identifiers.

It pins APR/Q6 module owners. Deployment checks exact live core hashes and that
both exact function names occur once with their expected owners. Standalone
ftrace ops cannot use tracefs `:mod:` syntax; this is checked before loading.
The two filters are verified again through `enabled_functions` after load.

Collection starts disabled. A worker must acknowledge the actual enabled state
and its unique nonce before the host reports ready. A fixed 32,768-record
allocation bounds storage; overflow disables collection. The module also has a
hard time bound, and an independent bounded worker (the qualified long run used nine minutes) stops/drains both hooks,
dumps stable records, then unloads the module. Only task-owned RAM files remain
until evidence retrieval. Nothing is installed in `/usr` or systemd.

The exact native 7.2.8 configuration and exported-symbol set were pinned for the
LLVM 19 module build. Seventy parser cases and 17 cases exercising the literal
callback/stop/unwind code passed ASan/UBSan (host Clang and native ARM64 GCC),
including no-fault failures, unknown/malformed packets, preserved nonzero DSP
status, four concurrent writers, buffer overflow and early failure cleanup.
Live v2 capture on the pinned boot was also qualified: 4,772 records, zero
drops/decode errors, 2,387 TX entries and 2,385 matched zero-status RX entries.
The user reported recurrent distortion. All token/address/map identities and
FIFO order matched; this narrowed evidence does not establish correct PCM or
electrical output. The observer stopped and unloaded successfully. The earlier
three-minute window captured no matched packets and is retained as an empty
window, separately from later live qualification.

Limitations: a TX record is function entry, not a successful-send receipt.
Header/token/status/address identity do not prove that PCM contents or DSP/TDM
output are correct. The observer can affect timing; absence of noisy playback
under observation is not a cure. It does not qualify system suspend. No sound,
Mic, PulseAudio monitor, mixer, direct I2C or PCM-memory read is performed.
