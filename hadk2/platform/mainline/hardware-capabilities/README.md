# Fingerprint and physical key declarations

The current phone's Goodix backend, `sailfish-fpd`, ordinary-user GetState and
Settings enrollment pages are present, while `Feature_FingerprintSensor` is
absent from `ssu-sysinfo`. V9 declared `Fingerprint=1`; that declaration was lost
when its broad hardware settings file was replaced by the narrower mainline
adaptation.

The same audit found all three physical key declarations missing from SSU,
despite the real Linux devices exposing power, volume up and volume down.
V9 declared these exact Qt keycodes in its `[Keys]` section.

This package adds only `91-marble-core-hw-settings.ini`. The filename
matches ssu-sysinfo's `*hw-settings*.ini` discovery rule, and the field is the
original V9 fields/keycodes. It does not change the battery-owned settings,
backend units, credentials, enrollment state or PIN. It sends no key event and
has no scriptlets. The earlier fingerprint-only candidate was never installed.

Acceptance requires the feature query to change from absent to present, the
previous hardware features to remain present, all three key queries to pass,
ordinary-user backend access to remain idle, and all relevant packages to verify.
Actual volume-key behavior, enrollment, matching, rejection and PIN fallback
require separate physical user acceptance.

Release 0.1-1 is installed. Fingerprint and hardware-key feature queries and the
three key queries pass, while prior features are preserved and ordinary-user
fingerprint state remains IDLE. MCE, Lipstick and fpd were not restarted. Physical
button behavior and fingerprint enrollment/matching are still pending.

References: [feature names](https://github.com/sailfishos/ssu-sysinfo/blob/master/lib/hw_feature.c)
and [CSD fragment discovery](https://github.com/sailfishos/ssu-sysinfo/blob/master/lib/ssusysinfo.c).
