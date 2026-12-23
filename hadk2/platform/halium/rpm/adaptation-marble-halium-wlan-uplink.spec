Name:           adaptation-marble-halium-wlan-uplink
Version:        0.1
Release:        3
Summary:        Halium WLAN uplink for Sailfish OS on mainline Xiaomi marble
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch
Requires:       droid-config-halium-marble
Requires:       connman
Requires:       iproute
Requires:       iw
Requires:       util-linux

%description
Acquire an IPv4 lease after the Android WLAN has associated and provide a
routed Ethernet uplink to the Sailfish ConnMan daemon. The separate target
assets supply the matching kernel modules and private nftables runtime.

%prep
%setup -q

%install
install -D -m 0755 phone-halium-wlan-client.sh %{buildroot}/usr/libexec/marble-halium-wlan-client
install -D -m 0755 phone-halium-wlan-uplink.sh %{buildroot}/usr/libexec/marble-halium-wlan-uplink
install -D -m 0644 wlan-assets.sha256 %{buildroot}/usr/share/marble-halium/wlan-assets.sha256
install -D -m 0644 marble-halium-wlan-uplink.service %{buildroot}/usr/lib/systemd/system/marble-halium-wlan-uplink.service

%files
%defattr(-,root,root,-)
/usr/libexec/marble-halium-wlan-client
/usr/libexec/marble-halium-wlan-uplink
/usr/share/marble-halium/wlan-assets.sha256
/usr/lib/systemd/system/marble-halium-wlan-uplink.service
