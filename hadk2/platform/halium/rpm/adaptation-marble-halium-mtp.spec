Name:           adaptation-marble-halium-mtp
Version:        0.1
Release:        7
Summary:        Sailfish OS USB MTP configuration for mainline Xiaomi marble
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch
Requires:       droid-config-halium-marble
Requires:       usb-moded
Requires:       buteo-mtp-qt5
Requires:       iproute
Requires:       util-linux

%description
ConfigFS and MTP profiles for the stock Sailfish USB mode daemon on Xiaomi
marble with a mainline Linux kernel. The daemon owns the gadget connection
after the board-specific controller preparation has completed.
A manually started service provides a bounded USB mode test window during
development boots and restores the diagnostic ECM gadget on exit.

%prep
%setup -q

%install
install -D -m 0644 20-marble-configfs.ini %{buildroot}/etc/usb-moded/20-marble-configfs.ini
install -D -m 0644 mtp_mode.ini %{buildroot}/etc/usb-moded/dyn-modes/20-marble-mtp.ini
install -D -m 0755 prepare-configfs.sh %{buildroot}/usr/libexec/marble-usb-moded-prepare
install -D -m 0755 mtp-window.sh %{buildroot}/usr/libexec/marble-usb-mtp-window
install -D -m 0755 check-ucsi-data-host.sh %{buildroot}/usr/libexec/marble-usb-check-ucsi-data-host
install -D -m 0644 90-marble-ucsi-data.rules %{buildroot}/lib/udev/rules.d/90-marble-ucsi-data.rules
install -D -m 0644 20-marble-configfs.conf %{buildroot}/usr/lib/systemd/system/usb-moded.service.d/20-marble-configfs.conf
install -D -m 0644 marble-usb-mtp-window.service %{buildroot}/usr/lib/systemd/system/marble-usb-mtp-window.service

%files
%defattr(-,root,root,-)
%config(noreplace) /etc/usb-moded/20-marble-configfs.ini
%config(noreplace) /etc/usb-moded/dyn-modes/20-marble-mtp.ini
/usr/libexec/marble-usb-moded-prepare
/usr/libexec/marble-usb-mtp-window
/usr/libexec/marble-usb-check-ucsi-data-host
/lib/udev/rules.d/90-marble-ucsi-data.rules
/usr/lib/systemd/system/marble-usb-mtp-window.service
%dir /usr/lib/systemd/system/usb-moded.service.d
/usr/lib/systemd/system/usb-moded.service.d/20-marble-configfs.conf
