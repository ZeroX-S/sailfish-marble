Name:           adaptation-marble-halium-battery
Version:        0.1
Release:        3
Summary:        Marble battery meter for the mainline Halium sidecar
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       adaptation-marble-halium-physical-radio >= 0.1-2
Requires:       systemd

# Keep the matched kernel module byte-for-byte intact.
%global __strip /usr/bin/true

%description
Load the matched Qualcomm battery module after the physical Type-C service
and publish the device's battery and charging state to Sailfish.

%prep
%setup -q

%install
install -D -m 0755 prepare.sh %{buildroot}/usr/libexec/marble-halium-battery/prepare.sh
for file in qcom_battmgr.ko SHA256SUMS kernel-module.sha256; do
    install -D -m 0644 "$file" "%{buildroot}/usr/share/marble-halium/battery/$file"
done
units=%{buildroot}/usr/lib/systemd/system
install -D -m 0644 marble-halium-battery.service "$units/marble-halium-battery.service"
mkdir -p "$units/marble-halium-development.target.wants"
ln -s ../marble-halium-battery.service "$units/marble-halium-development.target.wants/marble-halium-battery.service"

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-halium-battery
/usr/libexec/marble-halium-battery/prepare.sh
%dir /usr/share/marble-halium/battery
/usr/share/marble-halium/battery/*
/usr/lib/systemd/system/marble-halium-battery.service
/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-battery.service
