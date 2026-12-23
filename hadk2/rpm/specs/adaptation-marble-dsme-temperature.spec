Name: adaptation-marble-dsme-temperature
Version: 0.1
Release: 2.hadk2
License: LGPL-2.1-only
Summary: Marble DSME temperature observer and hardened IPHB wake-event module
AutoProv: no
ExclusiveArch: aarch64
%global debug_package %{nil}
%global _build_id_links none
%global __os_install_post %{nil}
Requires: adaptation-marble-halium-official-std >= 0.1-21
Requires: dsme = 0.84.9-1.13.2.jolla
Requires: libdsme = 0.67.0-1.7.4.jolla

%description
Installs Marble DSME thermal observer (marble-thermal.so) and hardened IPHB
module (marble-iphb.so with EPOLLWAKEUP alarm protection and whole-second
wakeup alignment) along with /etc/dsme/modules.conf.

%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/

%pre -p /bin/sh
set -eu
echo '2ff6e626e60e620f8b52663b3f6a4e35e33752a74049f29bd111ffa08b6bd42f  /usr/lib64/dsme/startup.so' | sha256sum -c -
echo '02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe  /usr/lib64/dsme/thermalmanager.so' | sha256sum -c -
echo '89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server' | sha256sum -c -
echo 'e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so' | sha256sum -c -

%files
%defattr(-,root,root,-)
%attr(0644,root,root) /etc/dsme/modules.conf
%attr(0755,root,root) /usr/lib64/dsme/marble-thermal.so
%attr(0755,root,root) /usr/lib64/dsme/marble-iphb.so
