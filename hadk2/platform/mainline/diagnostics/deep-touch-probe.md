# Deferred physical deep-sleep touch gate

Build `deep-touch-clock.c` statically with the native aarch64 Linux compiler and
stage the result as `deep-touch-clock` next to `deep-touch-probe.sh` in a private
phone runtime directory. Pass the freshly verified boot ID and `--check` first.

The `--run` transaction is prepared for a human-assisted USB unplug, 15-second
wait, finger double tap and USB reconnection. It records the non-grabbing physical
Goodix KEY_WAKEUP / MSC_GESTURE4 events, actual suspend time, suspend-success
counter and IRQ deltas. An RTC alarm provides a 28-second fallback. A pass needs
a real deep-suspend interval of at least eight seconds and Goodix wake before
that alarm. Settings and the alarm are restored on exit.

The 2026-12-15 readiness check passed; the user deferred the physical step.
`--run` was not started. Re-stage and re-check the current boot before scheduling
that step with the user. Event injection cannot replace the physical wake proof.
