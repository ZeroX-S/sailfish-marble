Name: adaptation-marble-ssu-devices
Version: 0.1
Release: 2
Summary: Describe verified Marble display, cameras, connectivity and inputs
License: MIT
BuildArch: noarch
Requires: ssu-sysinfo = 1.5.3-1.10.1.jolla
Requires: adaptation-marble-hardware-capabilities = 0.1-1
Requires: adaptation-marble-halium-official-std = 0.1-19
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Declare additional physical devices observed on the Marble mainline build.
Does not change drivers, audio capability flags, system services, settings
or the keyboard. Presence declarations do not certify peripheral behavior.
%install
install -Dm644 %{_sourcedir}/92-marble-verified-hw-settings.ini %{buildroot}/usr/share/csd/settings.d/92-marble-verified-hw-settings.ini
%files
%defattr(-,root,root,-)
/usr/share/csd/settings.d/92-marble-verified-hw-settings.ini
