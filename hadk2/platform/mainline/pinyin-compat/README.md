# Pinyin compatibility

[Stroke and focus revision 4](keyboards/README.md) passed both isolated RPM upgrades and rollbacks. Production keeps revision 2.

[Release 2](field-transition/README.md) is installed. Both layouts passed the device-side synthetic field transition checks.

The current .26 root still has the official TT9 Chinese dictionary and keyboard
packages, but lost the five V9 Pinyin handler/layout paths when the broader V9 UX
package was retired. This separate package restores only those paths from
`80086bd6b2b9b33a2e7bda271b57d6e05ab92ffe`.

`stage-v9.py V9_REPO OUTPUT_PAYLOAD` records the exact three source hashes and
two relative aliases. `build-rpm.sh PAYLOAD OUTPUT` creates a noarch RPM and
enforces the five-path boundary. The package has no install scriptlets, no dconf
default changes, no MCE/HTTP settings and no keyboard service restart.

Release 0.1-1 was the first installed baseline. Both installed layouts passed
the stock LayoutModel/handler/TT9 contract using an inspected historical checker
and a private editor fixture: nihao→你好, backspace, candidate selection/commit
and reset. No editor event was sent to live Maliit, and preferences were preserved.
Normal visible input, language switching and hidden-text behavior remain separate
physical acceptance gates. The stock jolla-keyboard transaction trigger restarts Maliit when the plugin directory changes.

The checker source and its build provenance are retained with this run's evidence,
not shipped as a launcher or system application. Do not mark the feature physically
accepted from package installation or a private fixture alone.
