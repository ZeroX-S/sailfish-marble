Name: adaptation-marble-usb-moded
Version: 1.0
Release: 5.marble1
Summary: Marble USB gadget controller, ECM rescue and camera policy
License: MIT AND GPL-2.0-only AND BSD-3-Clause
AutoReqProv: no
Requires: usb-moded
Requires: usb-moded-defaults
Requires: sailfish-policy
Requires: buteo-mtp-qt5
Requires: busybox-symlinks-dhcp
# This adaptation replaces the developer profile supplied by the stock board template.
Obsoletes: usb-moded-developer-mode <= 0.86.0+mer71-1.18.1.jolla
Provides: usb-moded-developer-mode = 0.86.0+mer71-1.18.1.jolla
# The earlier board package owned the rescue controller and policy drop-in.
Conflicts: droid-config-marble < 1.0-2.marble1

%description
USB mode switching, key-only USB rescue and camera access policy for Marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"
chmod 0755 "%{buildroot}/usr/local/libexec/marble-busybox" \
    "%{buildroot}/usr/local/libexec/marble-busybox.d/busybox"

%files -f %{marble_stage}/files/%{name}
