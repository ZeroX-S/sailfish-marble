%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-halium-hwc2-session
Version: 0.1
Summary: Verified Halium HWC2 Sailfish session for Xiaomi marble
License: GPL-2.0-only
Group: Unspecified
Release: 57
AutoReqProv: no
Requires: /bin/sh
Requires: droid-config-halium-marble
Requires: ld-linux-aarch64.so.1()(64bit)
Requires: ld-linux-aarch64.so.1(GLIBC_2.17)(64bit)
Requires: libEGL.so.1()(64bit)
Requires: libc.so.6()(64bit)
Requires: libc.so.6(GLIBC_2.17)(64bit)
Requires: libc.so.6(GLIBC_2.34)(64bit)
Requires: libgralloc.so.1()(64bit)
Requires: libhwc2.so.1()(64bit)
Requires: libhybris-libEGL
Requires: lipstick-jolla-home-qt5
Requires: mtdev
Requires: qt5-plugin-generic-evdev
Requires: qt5-qpa-hwcomposer-plugin
Requires: rtld(GNU_HASH)
Requires: shadow-utils
Provides: adaptation-marble-halium-hwc2-session = 0.1-56

%description
Prepares the verified device-local graphics assets, then checks the live
Android allocator, composer and Adreno EGL before starting the stock
Sailfish user session on a persistent Marble Halium root and prepares the
local device owner's Settings role.

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"

%posttrans
if [ -x /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh ]; then
    /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh
fi


%files
%defattr(-,root,root,-)
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/0a
%artifact %attr(0777,root,root) /usr/lib/.build-id/0a/e06901a57d7441047afa47cdacabcd9991f844
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/94
%artifact %attr(0777,root,root) /usr/lib/.build-id/94/90f2cd013cf96930926b0730d4e5c265bd9c8e
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/b6
%artifact %attr(0777,root,root) /usr/lib/.build-id/b6/5698187cf8160c0698e0a60e368a0a1afcc47f
%attr(0644,root,root) /usr/lib/systemd/system/droid-hal-init.service.d/96-marble-hwc2-prepare.conf
%dir %attr(0755,root,root) /usr/lib/systemd/system/marble-halium-development.target.wants
%attr(0777,root,root) /usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-hwc2-session.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-hwc2-prepare.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-hwc2-session.service
%dir %attr(0755,root,root) /usr/libexec/marble-halium-hwc2
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/egl-probe
/usr/libexec/marble-halium-hwc2/generate-lipstick-dropin.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/hwc2-probe
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/phone-graphics-touch.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/prepare-marble-sde-atomic-sync.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/probe-native-drm
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/probe-phone-kgsl.sh
/usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/start-sailfish-ui.sh
%attr(0755,root,root) /usr/libexec/marble-halium-hwc2/start-sidecar-hwc2-session.sh
%dir %attr(0755,root,root) /usr/share/marble-halium/graphics
%attr(0644,root,root) /usr/share/marble-halium/graphics/hwc2-hardware.sha256
%attr(0644,root,root) /usr/share/marble-halium/graphics/lipstick-hwc2.conf
