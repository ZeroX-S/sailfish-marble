# Marble HADK verification

[Current device report](../../../../../work/marble-mainline/hadk-after11-20261218/RESULT.md) · [All checks](../../../../../work/marble-mainline/hadk-after11-20261218/ACCEPTANCE.md)

The baseline is a single authenticated 5.3.0.26 / 7.2.8 boot. The probes avoid setting Android properties, claiming the active compositor, modifying sound, activating a camera or accessing personal media. qt-read.sh needs a manually lit display for the second phase and records only timing counts. read-hidl.sh only requests the sensor inventory. The two rpm tests use the private uploader. Neither installs packages. Do not enable the ADC overlay on a running phone or load the new ABI with existing modules.

## Recheck this evidence

Run the following from the repository root. The module reader inspects the actual release tarball, the observed boot list, and other installed build IDs. The report checks sensor activity, the four kernel profiles, archived package results, parent and independent libhybris loads, and completeness of all feature rows. It fails on a changed input contract. It is a validation of this capture and not a generic pass prediction for another device.

~~~sh
d=work/marble-mainline/hadk-after11-20261218
a=platforms/xiaomi/marble-sailfish/mainline/hadk-audit
python3 "$a/compare-modules.py" work/marble-mainline/release-official-lvm2-v5/modules-7.2.8-uncompressed.tar.zst "$d/modules.log" > "$d/module-summary.json"
python3 "$a/verify-audit.py" "$d"
~~~

The 25 checklist rows follow the [official checklist](https://hadk.sailfishos.org/ha-checklist/). The feature table retains the IDs of the 80 project checks. Unverified results never count as passing. Source and package hashes for this review are included in the report directory.

For a separate kernel configuration build, use prepare-kernel.sh with the private build directory and a clean 7.2.8 validation source. It requires the recorded r56 CSI2 declaration. evaluate-kernel.sh restores the QSEECOM Kconfig stanza from the r56.7 patch in the disposable copy. check-profiles.sh adds the two further profiles. compile-objects.sh checks 25 ARM64 objects. Full release integration requires the complete device patches, kernel, external modules and a boot validation cycle. kernel-rpm/build.sh only packages the old baseline. It excludes the four modules already owned by the fingerprint package.
