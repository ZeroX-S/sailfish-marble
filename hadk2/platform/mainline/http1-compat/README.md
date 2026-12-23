# HTTP/1 environment ownership

The phone retained three unowned V9 HTTP/1 configuration files. Their current
contents match the exact V9 commit. This package owns those same bytes and
restores the missing `environment.d` alias for future user sessions. It has no
scriptlets and does not reload managers or restart current applications.

Release 0.1-1 has been installed and verified on the current phone: all four paths
are owned, three prior file contents are unchanged, and the Lipstick/MCE/PulseAudio
PIDs remained unchanged. Future-session and individual app behavior remain
separate checks; interface-bound Wi-Fi HTTP/TLS connectivity also passed.

The installer must compare-and-swap the three live hashes, reject any existing
owner or alias conflict, preserve the original files and metadata, and verify
that the only package-inventory change is this package. User changes after
installation are protected as config files.

Rollback is removal of this package followed by restoration of the pre-existing
three-file backup. A simple uninstall by itself would remove previously unowned
files, so use the recorded transaction backup when restoring the old state.
Application network behavior remains a separate acceptance gate.
