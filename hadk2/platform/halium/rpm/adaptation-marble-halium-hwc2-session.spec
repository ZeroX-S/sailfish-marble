Name:           adaptation-marble-halium-hwc2-session
Version:        0.1
Release:        10
Summary:        Verified Halium HWC2 Sailfish session for Xiaomi marble
License:        GPL-2.0-only
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       droid-config-halium-marble
Requires:       lipstick-jolla-home-qt5
Requires:       qt5-qpa-hwcomposer-plugin
Requires:       qt5-plugin-generic-evdev
Requires:       mtdev
Requires:       libhybris-libEGL
Requires:       shadow-utils

%description
Prepares the verified device-local graphics assets, then checks the live
Android allocator, composer and Adreno EGL before starting the stock
Sailfish user session on a persistent Marble Halium root and prepares the
local device owner's Settings role.

%prep
%setup -q

%install
for file in start-sidecar-hwc2-session.sh start-sailfish-ui.sh prepare-sidecar-hwc2-lxc.sh prepare-marble-sde-atomic-sync.sh probe-phone-kgsl.sh phone-graphics-touch.sh egl-probe hwc2-probe probe-native-drm; do
    install -D -m 0755 "$file" "%{buildroot}/usr/libexec/marble-halium-hwc2/$file"
done
install -D -m 0644 lipstick-hwc2.conf %{buildroot}/usr/share/marble-halium/graphics/lipstick-hwc2.conf
install -D -m 0644 hwc2-hardware.sha256 %{buildroot}/usr/share/marble-halium/graphics/hwc2-hardware.sha256
for unit in marble-halium-hwc2-prepare.service marble-halium-hwc2-session.service; do
    install -D -m 0644 "$unit" "%{buildroot}/usr/lib/systemd/system/$unit"
done
install -D -m 0644 96-marble-hwc2-prepare.conf %{buildroot}/usr/lib/systemd/system/droid-hal-init.service.d/96-marble-hwc2-prepare.conf
install -d %{buildroot}/usr/lib/systemd/system/marble-halium-development.target.wants
ln -s ../marble-halium-hwc2-session.service \
    %{buildroot}/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-hwc2-session.service

%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-halium-hwc2
/usr/libexec/marble-halium-hwc2/*
%dir /usr/share/marble-halium/graphics
/usr/share/marble-halium/graphics/lipstick-hwc2.conf
/usr/share/marble-halium/graphics/hwc2-hardware.sha256
/usr/lib/systemd/system/marble-halium-hwc2-prepare.service
/usr/lib/systemd/system/marble-halium-hwc2-session.service
/usr/lib/systemd/system/droid-hal-init.service.d/96-marble-hwc2-prepare.conf
%dir /usr/lib/systemd/system/marble-halium-development.target.wants
/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-hwc2-session.service
