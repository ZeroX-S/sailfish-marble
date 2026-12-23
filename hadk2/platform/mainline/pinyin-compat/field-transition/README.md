# Pinyin editor boundary checks

Release 2 resets Pinyin composition on entry to a hidden field or a field with prediction disabled. It ignores delayed selection of a candidate when there is no active composition, or if the candidate is absent. Direct ASCII keys continue to use the stock handler fallback. Neither the dictionary nor the two layout aliases change.

Use stage.py with the exact V9-derived release 1 payload and an empty output path, then package.sh with the new payload, old RPM and unused output directory. The package check requires exactly one changed file and unchanged dependencies. The stock jolla-keyboard package owns a transaction trigger on the Maliit plugin directory. This restarts the keyboard even though the compatibility RPM has no scriptlets. Schedule updates while no typing is in progress.

The ARM64 fixture uses the Sailfish SDK. On the device, run-fixture.sh consumes a temporary archive containing check-fields, optionally with the test handlers directory. It runs under defaultuser using a private home, minimal Qt platform and synthetic editor. No live typing, field data or user layout changes are involved.

[Verification of the installed handler](../../../../../../work/marble-mainline/daily-after11-20261218/pinyin/updated.log)
