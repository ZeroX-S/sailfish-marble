Name: adaptation-marble-halium-nfc
Version: 0.1
Release: 3
Summary: Marble mainline NFC transport for the Android HAL
License: GPL-2.0-only
BuildArch: aarch64
ExclusiveArch: aarch64
Source0: %{name}-%{version}.tar.gz
Requires(pre): shadow-utils
Requires: nfcd = 1.2.8-1.18.1.jolla
Requires: nfcd-binder-plugin
Requires: nfcd-mce-plugin
Requires: libncicore = 1.2.0-1.9.1.jolla
%global __provides_exclude_from ^%{_libexecdir}/marble-halium-nfc/libncicore[.]so[.]1$

%description
Load the board-specific NFC transport and expose its device to the Marble
Android container. Sailfish nfcd connects to the original HAL over Binder.
Limit NFC-F polling to passive mode on the Marble controller and grant the
local device owner access to the settings enable switch.

%prep
%setup -q

%build

%install
install -D -m 0755 prepare-sidecar-nfc.sh %{buildroot}%{_libexecdir}/marble-halium-nfc/prepare.sh
install -m 0755 nfcd %{buildroot}%{_libexecdir}/marble-halium-nfc/nfcd
install -m 0644 libncicore.so.1 %{buildroot}%{_libexecdir}/marble-halium-nfc/libncicore.so.1
install -D -m 0644 marble-libncicore.conf %{buildroot}%{_sysconfdir}/libncicore.conf
install -D -m 0644 marble-halium-nfc-device.service %{buildroot}%{_unitdir}/marble-halium-nfc-device.service
install -D -m 0644 90-marble-nfc-device.conf %{buildroot}%{_unitdir}/nfcd.service.d/90-marble-nfc-device.conf
install -d %{buildroot}%{_datadir}/marble-halium/nfc
install -m 0644 marble-nci.ko imports SHA256SUMS %{buildroot}%{_datadir}/marble-halium/nfc/

# The checksum covers the exact module passed to Kbuild.
%global __strip /bin/true

%pre
getent group nfc >/dev/null || groupadd -r nfc || exit 1
getent passwd nfc >/dev/null || useradd -r -g nfc -d /var/lib/nfcd -s /sbin/nologin -M nfc || exit 1

%post
if [ -d /var/lib/nfcd ] && [ ! -L /var/lib/nfcd ]; then
    chown nfc:nfc /var/lib/nfcd
fi

%files
%defattr(-,root,root,-)
%{_libexecdir}/marble-halium-nfc
%config(noreplace) %{_sysconfdir}/libncicore.conf
%{_unitdir}/marble-halium-nfc-device.service
%{_unitdir}/nfcd.service.d/90-marble-nfc-device.conf
%{_datadir}/marble-halium/nfc
