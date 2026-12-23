Name: adaptation-marble-halium-bluetooth
Version: 0.1
Release: 4
Summary: Marble Bluetooth through the Android HCI HAL
License: GPL-2.0-only AND BSD-3-Clause
BuildArch: aarch64
ExclusiveArch: aarch64
Source0: %{name}-%{version}.tar.gz
Requires: bluez5

# Kernel module hashes refer to the exact Kbuild output.
%global __strip /bin/true

%description
Stage the Marble UART and read-only firmware partition for the Android
Bluetooth HAL. BlueZ uses bluebinder and the Linux virtual HCI device.

%prep
%setup -q

%build

%install
install -D -m 0755 prepare-sidecar-bluetooth.sh %{buildroot}%{_libexecdir}/marble-halium-bluetooth/prepare.sh
install -m 0755 bluebinder %{buildroot}%{_libexecdir}/marble-halium-bluetooth/bluebinder
install -D -m 0644 marble-halium-bluetooth-device.service %{buildroot}%{_unitdir}/marble-halium-bluetooth-device.service
install -D -m 0644 marble-halium-bluebinder.service %{buildroot}%{_unitdir}/marble-halium-bluebinder.service
install -D -m 0644 96-marble-halium-bluebinder.conf %{buildroot}%{_unitdir}/bluetooth.service.d/96-marble-halium-bluebinder.conf
install -d %{buildroot}%{_datadir}/marble-halium/bluetooth
install -m 0644 assets/* %{buildroot}%{_datadir}/marble-halium/bluetooth/
install -d -m 0700 %{buildroot}/var/lib/marble-halium/bluetooth

%files
%defattr(-,root,root,-)
%{_libexecdir}/marble-halium-bluetooth
%{_unitdir}/marble-halium-bluetooth-device.service
%{_unitdir}/marble-halium-bluebinder.service
%{_unitdir}/bluetooth.service.d/96-marble-halium-bluebinder.conf
%{_datadir}/marble-halium/bluetooth
%dir %attr(0700,root,root) /var/lib/marble-halium/bluetooth
