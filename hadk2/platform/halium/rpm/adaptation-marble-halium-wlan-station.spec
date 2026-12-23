Name:           adaptation-marble-halium-wlan-station
Version:        0.2
Release:        2
Summary:        Android Wi-Fi HIDL and D-Bus integration with Sailfish ConnMan
License:        GPL-2.0-only AND BSD-3-Clause AND Apache-2.0 AND (AFL-2.1 OR GPL-2.0-or-later)
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       adaptation-marble-halium-physical-radio
Requires:       connman
Requires:       glib2
Requires:       libgbinder
Requires:       lxc
Requires:       systemd
Requires:       util-linux
Requires:       shadow-utils
AutoReqProv:    no

# The station checks these matched executable and module bytes before use.
%global __os_install_post %{nil}

%description
The original vendor IWifi HAL and an Android 12.1 supplicant with both HIDL
and standard D-Bus interfaces share Sailfish's physical network namespace.
Unmodified ConnMan and Settings manage scanning, saved profiles, association,
DHCP and DNS directly on wlan0. A controller follows ConnMan's Powered state
through the actual Android HAL. No virtual Ethernet or NAT is used.

%prep
%setup -q

%pre
if getent group 1010 >/dev/null; then
    test "$(getent group marble-wifi | cut -d: -f3)" = 1010 || exit 1
else
    /usr/sbin/groupadd --gid 1010 marble-wifi || exit 1
fi
if getent passwd 1010 >/dev/null; then
    test "$(id -u marble-wifi 2>/dev/null)" = 1010 || exit 1
    test "$(id -g marble-wifi 2>/dev/null)" = 1010 || exit 1
else
    /usr/sbin/useradd --system --uid 1010 --gid 1010 --home-dir /nonexistent \
        --no-create-home --shell /sbin/nologin marble-wifi || exit 1
fi

%install
destination=%{buildroot}/usr/libexec/marble-halium-wlan-station
for executable in ./*.sh wpa_supplicant run-android-wifi wifi-connman-controller v9-wifi-profile; do
    install -D -m 0755 "$executable" "$destination/$executable"
done
install -D -m 0644 marble_wlan_state.ko "$destination/marble_wlan_state.ko"
install -D -m 0644 SHA256SUMS "$destination/SHA256SUMS"
units=%{buildroot}/usr/lib/systemd/system
install -D -m 0644 marble-halium-wlan-station.service "$units/marble-halium-wlan-station.service"
install -D -m 0644 91-marble-wifi-control-connman.conf "$units/connman.service.d/91-marble-wifi-control.conf"
install -D -m 0644 91-marble-wifi-control-supplicant.conf "$units/wpa_supplicant.service.d/91-marble-wifi-control.conf"
install -D -m 0644 marble-wifi-control.conf %{buildroot}/usr/share/dbus-1/system.d/marble-wifi-control.conf
install -D -m 0644 BUILD-INPUTS.sha256 "$destination/BUILD-INPUTS.sha256"

%post
/usr/bin/systemctl daemon-reload >/dev/null 2>&1 || :

%postun
/usr/bin/systemctl daemon-reload >/dev/null 2>&1 || :

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-halium-wlan-station
/usr/libexec/marble-halium-wlan-station/*
/usr/lib/systemd/system/marble-halium-wlan-station.service
/usr/lib/systemd/system/connman.service.d/91-marble-wifi-control.conf
/usr/lib/systemd/system/wpa_supplicant.service.d/91-marble-wifi-control.conf
/usr/share/dbus-1/system.d/marble-wifi-control.conf
%license COPYING.wpa COPYING.dbus
