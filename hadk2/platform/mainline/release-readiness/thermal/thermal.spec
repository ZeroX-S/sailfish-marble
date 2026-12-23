Name: adaptation-marble-dsme-temperature
Version: 0.1
Release: 1
Summary: Observe Marble battery and CPU temperatures through DSME
License: LGPL-2.1-only
Requires: dsme = 0.84.9-1.13.2.jolla
Requires: libdsme = 0.67.0-1.7.4.jolla
Requires: adaptation-marble-halium-official-std = 0.1-19
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Read real battery and CPU temperatures. Keep hardware cooling and existing
policy intact. No surface proxy is provided. The exact startup list for the
pinned DSME release gains one optional observer before the bus connector.
No restart is performed by this package.
%install
install -Dm755 %{_sourcedir}/marble-thermal.so %{buildroot}/usr/lib64/dsme/marble-thermal.so
install -Dm644 %{_sourcedir}/modules.conf %{buildroot}/etc/dsme/modules.conf
%pre
set -eu
echo '2ff6e626e60e620f8b52663b3f6a4e35e33752a74049f29bd111ffa08b6bd42f  /usr/lib64/dsme/startup.so'|sha256sum -c -
echo '02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe  /usr/lib64/dsme/thermalmanager.so'|sha256sum -c -
echo '89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server'|sha256sum -c -
if [ -e /etc/dsme/modules.conf ] || [ -L /etc/dsme/modules.conf ];then
 [ "$1" -gt 1 ] && rpm -qf /etc/dsme/modules.conf | grep -q '^adaptation-marble-dsme-temperature-' || exit 1
fi
%files
%defattr(-,root,root,-)
/etc/dsme/modules.conf
/usr/lib64/dsme/marble-thermal.so
