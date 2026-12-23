# Marble early GPU readiness

The standard-19 HWC2 startup helper opens KGSL as soon as the character device, its major/minor and driver binding agree. On this handset the node was visible before the driver finished GPU initialization. The first open failed. The existing sensor pre-start hook later prepared the display correctly while the failed systemd unit remained visible to boot feedback.

The optional RPM directs only the initial HWC2 preparation ExecStart to a derived copy of the verified standard-19 scripts. A short wait precedes the original probe. The helper recognizes the GPU completion marker after the latest KGSL initialization, ignoring the earlier module-ready marker. There are at most 25 polls spaced by 50 ms. BusyBox limits the helper to two seconds with a one-second termination grace. If a marker is unavailable, the original device probe still decides whether preparation succeeds. No new service dependency or global udev wait is added. The verified fallback, stop path, manifest, port permissions and original error reporting remain intact.

Build on ARM64 Linux with the source directory containing the two exact standard-19 HWC2 scripts. The test suite exercises the actual wait helper with simulated kernel messages, including resets, failures and timeouts.

~~~sh
bash build.sh "$STANDARD19_HWC2_DIR" "$NEW_OUTPUT"
~~~

To revert, uninstall only adaptation-marble-kgsl-ready. Package scriptlets reload systemd metadata and do not restart active services. Do not manually restart HWC2 preparation on a running desktop.

[Timing and deployment evidence](../../../../../../work/marble-mainline/hwc2-recovery-20261218/RESULT.md)
