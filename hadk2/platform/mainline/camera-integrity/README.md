# Official LVM camera package

Release 56.5.1 reconciles the three differences between the 56.5 development package and the deployed official LVM image. The launcher checks the official hardware marker and uses the official BusyBox path. Its manifest matches the already deployed digest and permissions. The development target link is omitted. Camera startup remains controlled by the multi-user service from official-std. The 56.5 service under /usr is still present and is not selected by systemd.

Build with the exact 56.5 RPM and the repository's halium/rpm/adaptation-marble-halium-camera.spec on ARM64 Linux. The script verifies all retained metadata, dependencies, scripts and payload digests. It refuses a different development base.

~~~sh
bash build-official.sh "$BASE_56_5" "$SPEC" "$NEW_OUTPUT"
~~~

The package is specific to the official image. Do not use it on a development-target root. Restoring the unmodified older RPM alone would also restore development paths. The tested deployment worker preserves and reinstates the two prior official files and removes only the matching development symlink on failure.

[Phone transaction and rollback checks](../../../../../work/marble-mainline/daily-after11-20261218/cam-apply.log)
