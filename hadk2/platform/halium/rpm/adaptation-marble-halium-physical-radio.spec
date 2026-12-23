Name:           adaptation-marble-halium-physical-radio
Version:        0.1
Release:        2
Summary:        Physical USB and Wi-Fi preparation for the Marble Halium sidecar
License:        GPL-2.0-only AND LicenseRef-Proprietary-Firmware
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       droid-config-halium-marble
Requires:       systemd
Requires:       util-linux
Requires:       iproute
Requires:       tar
Requires:       gzip

%description
Prepare the Marble USB Type-C controller and Wi-Fi interface when the
dedicated Sailfish/Halium sidecar boots. Supplies the verified firmware and
module payloads that match the booted kernel module tree.

%prep
%setup -q

%install
for script in prepare-sidecar-radio.sh phone-core-typec.sh phone-core-wlan.sh; do
    install -D -m 0755 "$script" "%{buildroot}/usr/libexec/marble-halium-physical-radio/$script"
done
for file in typec.tar.gz wlan.tar.gz typec-modules.sha256 wlan-modules.sha256 SHA256SUMS; do
    install -D -m 0644 "$file" "%{buildroot}/usr/share/marble-halium/physical-radio/$file"
done
units=%{buildroot}/usr/lib/systemd/system
wants=$units/marble-halium-development.target.wants
install -D -m 0644 marble-halium-physical-radio@.service "$units/marble-halium-physical-radio@.service"
install -d "$wants"
for component in typec wlan; do
    ln -s ../marble-halium-physical-radio@.service "$wants/marble-halium-physical-radio@$component.service"
done

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-halium-physical-radio
/usr/libexec/marble-halium-physical-radio/*.sh
%dir /usr/share/marble-halium/physical-radio
/usr/share/marble-halium/physical-radio/*
/usr/lib/systemd/system/marble-halium-physical-radio@.service
%dir /usr/lib/systemd/system/marble-halium-development.target.wants
/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-physical-radio@*.service
