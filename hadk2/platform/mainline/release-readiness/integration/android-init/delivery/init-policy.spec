%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-init-policy
Version: 0.1
Release: 1.hadk2.7
Summary: Offline assembly of Marble Halium hardware service overrides
License: GPL-2.0-only
ExclusiveArch: aarch64
Requires: kernel-uname-r(7.2.8-marble-hadk2)
Requires: adaptation-marble-halium-official-std = 0.1-19.hadk2.2
Requires: adaptation-marble-startup-readiness = 0.1-2.hadk2.2
Requires: adaptation-marble-halium-sensors = 0.1-56.hadk2.2
Requires: lxc = 6.0.6+git2-1.8.4.jolla
AutoReqProv: no
%description
Line edits and input checks for a separate hardware container root.
No vendor files, active configuration, service, hooks or executable payload.
%install
base=%{buildroot}/usr/share/marble-init-policy
mkdir -p "$base"
cp -R %{_sourcedir}/policy/. "$base/"
find "$base" -type d -exec chmod 755 {} +
find "$base" -type f -exec chmod 644 {} +
%files
%defattr(-,root,root,-)
/usr/share/marble-init-policy
