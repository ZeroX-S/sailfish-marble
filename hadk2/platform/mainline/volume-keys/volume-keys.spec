Name: adaptation-marble-volume-keys
Version: 0.1
Release: 5
Summary: Route both Marble volume buttons into Lipstick and the Nemo media policy
License: GPL-2.0-only AND LGPL-2.1-or-later
BuildArch: aarch64
AutoReqProv: no
Requires: adaptation-marble-halium-official-std >= 0.1-20
Requires: adaptation-marble-halium-hwc2-session >= 0.1-57
Requires: adaptation-marble-halium-audio = 0.1-56.6
Requires: pulseaudio = 17.0+git2-1.13.3.jolla
Requires: pulseaudio-modules-nemo-parameters = 14.2.33-1.7.3.jolla
Requires: pulseaudio-modules-nemo-stream-restore = 14.2.33-1.7.3.jolla
Requires: pulseaudio-modules-nemo-mainvolume = 14.2.33-1.7.3.jolla
Requires: qt5-plugin-generic-evdev
Requires: lipstick-qt5
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Select only the volume keys for the existing Lipstick Qt input handler.
Use the release-matched Nemo mode provider, volume proxy, media and call
tables, and existing UCM activation. No key forwarding daemon, new device
permissions, launcher entries or automatic service restarts.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%posttrans
if [ -x /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh ]; then
    /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh
fi
%files
%defattr(-,root,root,-)
/usr/libexec/marble-volume-keys
%dir %attr(0755,root,root) /etc/systemd/user/lipstick.service.d
/etc/systemd/user/pulseaudio.service.d/zz-marble-media-volume.conf
/lib/udev/rules.d/91-marble-volume-keys.rules
/usr/share/marble-volume-keys
