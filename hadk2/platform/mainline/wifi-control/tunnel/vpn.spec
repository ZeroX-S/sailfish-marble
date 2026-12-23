%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: adaptation-marble-connman-vpn
Summary: Isolate the lifetime of IPv4 and IPv6 VPN network route values
Version: 1.40+git44
Release: 1
License: GPL-2.0-only
ExclusiveArch: aarch64
Requires: connman = 1.40+git44-1.50.1.jolla
Requires: connman-plugin-vpn-wireguard = 1.40+git44-1.50.1.jolla
Requires: connman-configs-sailfish = 0.11.32-1.25.1.jolla
Requires: adaptation-marble-halium-wlan-station = 0.1-56.1
Requires: glib2 = 2.88.3+git2-1.12.1.jolla
%description
Use a separately named build of the matching VPN provider. Preserve the
distribution WireGuard client, the access policy and all the other plugins.
This package only installs files. It does not control running services.
%install
install -Dm755 %{_sourcedir}/marble_vpn.so %{buildroot}/usr/lib64/connman/plugins/marble_vpn.so
install -Dm644 %{_sourcedir}/95-marble-vpn.conf %{buildroot}/etc/connman/main.conf.d/95-marble-vpn.conf
%files
%defattr(-,root,root,-)
%dir /usr/lib64/connman/plugins
/usr/lib64/connman/plugins/marble_vpn.so
/etc/connman/main.conf.d/95-marble-vpn.conf
