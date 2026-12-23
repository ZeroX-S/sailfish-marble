%global _build_id_links none
%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-usb-modes
Version: 0.86.0+mer71
Release: 2
Summary: Marble USB mode selection for ConfigFS
License: LGPL-2.0-only AND (AFL-2.1 OR GPL-2.0-or-later)
Requires: usb-moded = 0.86.0+mer71-1.18.1.jolla
Requires: adaptation-marble-halium-official-std >= 0.1-19
Requires: buteo-mtp-qt5 = 0.9.14-1.12.3.jolla
AutoProv: no

%description
Private build of the Sailfish USB daemon with duplicate legacy
developer profiles filtered when the Marble profile is available.
Use UCSI and port roles to distinguish Type-C charging and data.
Inherits the original unit policy. No service restarts are performed.

%install
install -Dm755 %{_sourcedir}/usb_moded %{buildroot}/usr/libexec/marble-usb/usb_moded
install -Dm644 %{_sourcedir}/95-marble-profiles.conf %{buildroot}/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
install -Dm644 %{_sourcedir}/LICENSE %{buildroot}/usr/share/licenses/%{name}/usb-moded
install -Dm644 %{_sourcedir}/dbus-gmain/COPYING %{buildroot}/usr/share/licenses/%{name}/dbus-gmain

%files
%defattr(-,root,root,-)
/usr/libexec/marble-usb
/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
/usr/share/licenses/%{name}
