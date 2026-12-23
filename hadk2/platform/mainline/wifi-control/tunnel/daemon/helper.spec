%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: adaptation-marble-connmand-trial
Summary: Optional Marble connection manager for temporary network tests
Version: 1.40+git44
Release: 1
License: GPL-2.0-only
ExclusiveArch: aarch64
Requires: connman = 1.40+git44-1.50.1.jolla
Requires: connman-plugin-vpn-wireguard = 1.40+git44-1.50.1.jolla
Requires: connman-configs-sailfish = 0.11.32-1.25.1.jolla
Requires: adaptation-marble-halium-wlan-station = 0.1-56.1
Requires: glib2 = 2.88.3+git2-1.12.1.jolla
Conflicts: adaptation-marble-connman-vpn
%description
A private build of the matching Sailfish connection manager with fixes
for split VPN gateway selection, address families and DNS cleanup.
The system manager is unchanged. The test runner supplies an isolated
network environment. This package has no service definition.
%install
install -Dm755 %{_sourcedir}/split-fixed %{buildroot}/usr/libexec/marble-net-test/connmand
%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-net-test
/usr/libexec/marble-net-test/connmand
