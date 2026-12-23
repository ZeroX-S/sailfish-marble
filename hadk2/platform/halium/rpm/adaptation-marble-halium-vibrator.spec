Name: adaptation-marble-halium-vibrator
Version: 0.1
Release: 1
Summary: Android vibrator and Sailfish feedback for Xiaomi marble
License: GPL-2.0-only AND BSD-3-Clause AND LGPL-2.0-or-later AND (Apache-2.0 WITH LLVM-exception)
Source0: %{name}-%{version}.tar.gz
ExclusiveArch: aarch64
Requires: lxc
Requires: ngfd = 1.4.13-1.13.5.jolla
Requires: ngfd-settings-sailfish = 0.11.32-1.25.1.jolla
Requires: libgbinder >= 1.1.56

%global __strip /bin/true
%global debug_package %{nil}
%global __requires_exclude_from ^%{_datadir}/marble-halium/vibrator/.*$
%global __provides_exclude_from ^%{_datadir}/marble-halium/vibrator/.*$

%description
Start the Android AIDL vibrator on the Marble SPMI haptics device and
make the Binder feedback plugin available to the Sailfish user service.

%prep
%setup -q

%build

%install
install -D -m 0755 start-sidecar-vibrator.sh %{buildroot}%{_libexecdir}/marble-halium-vibrator/start
install -D -m 0644 marble-halium-vibrator.service %{buildroot}%{_unitdir}/marble-halium-vibrator.service
install -D -m 0644 marble-halium-vibrator-ngfd.conf \
    %{buildroot}%{_prefix}/lib/systemd/user/ngfd.service.d/96-marble-halium-vibrator.conf
install -d %{buildroot}%{_unitdir}/marble-halium-development.target.wants
ln -s ../marble-halium-vibrator.service %{buildroot}%{_unitdir}/marble-halium-development.target.wants/marble-halium-vibrator.service
install -d %{buildroot}%{_datadir}/marble-halium/vibrator
cp -a vibrator/. %{buildroot}%{_datadir}/marble-halium/vibrator/

%files
%defattr(-,root,root,-)
%license COPYING.ngfd-vibrator
%{_libexecdir}/marble-halium-vibrator
%{_unitdir}/marble-halium-vibrator.service
%{_unitdir}/marble-halium-development.target.wants/marble-halium-vibrator.service
%{_prefix}/lib/systemd/user/ngfd.service.d/96-marble-halium-vibrator.conf
%{_datadir}/marble-halium/vibrator
