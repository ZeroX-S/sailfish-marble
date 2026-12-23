%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-volume-keys
Version: 0.1
Summary: Route both Marble volume buttons into Lipstick and the Nemo media policy
License: GPL-2.0-only AND LGPL-2.1-or-later
Group: Unspecified
Release: 5
AutoReqProv: no
Requires: adaptation-marble-halium-audio = 0.1-56.6
Requires: lipstick-qt5
Requires: pulseaudio = 17.0+git2-1.13.3.jolla
Requires: pulseaudio-modules-nemo-mainvolume = 14.2.33-1.7.3.jolla
Requires: pulseaudio-modules-nemo-parameters = 14.2.33-1.7.3.jolla
Requires: pulseaudio-modules-nemo-stream-restore = 14.2.33-1.7.3.jolla
Requires: qt5-plugin-generic-evdev
Requires: adaptation-marble-halium-hwc2-session >= 0.1-57
Requires: adaptation-marble-halium-official-std >= 0.1-20

%description
Select only the volume keys for the existing Lipstick Qt input handler.
Use the release-matched Nemo mode provider, volume proxy, media and call
tables, and existing UCM activation. No key forwarding daemon, new device
permissions, launcher entries or automatic service restarts.

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"

%posttrans
if [ -x /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh ]; then
    /usr/libexec/marble-halium-hwc2/refresh-lipstick-dropin.sh
fi


%files
%defattr(-,root,root,-)
%dir %attr(0755,root,root) /etc/systemd/user/lipstick.service.d
%attr(0644,root,root) /etc/systemd/user/pulseaudio.service.d/zz-marble-media-volume.conf
%attr(0644,root,root) /lib/udev/rules.d/91-marble-volume-keys.rules
%dir %attr(0755,root,root) /usr/libexec/marble-volume-keys
%attr(0775,root,root) /usr/libexec/marble-volume-keys/module-marble-media-role.so
%dir %attr(0755,root,root) /usr/share/marble-volume-keys
%attr(0644,root,root) /usr/share/marble-volume-keys/default.pa
/usr/share/marble-volume-keys/lipstick-evdevkeyboard.spec
%attr(0644,root,root) /usr/share/marble-volume-keys/mainvolume-listening-time-notifier.conf
%dir %attr(0755,root,root) /usr/share/marble-volume-keys/parameters
%dir %attr(0755,root,root) /usr/share/marble-volume-keys/parameters/algs
%dir %attr(0755,root,root) /usr/share/marble-volume-keys/parameters/algs/mainvolume
%attr(0644,root,root) /usr/share/marble-volume-keys/parameters/algs/mainvolume/ihf
%dir %attr(0755,root,root) /usr/share/marble-volume-keys/parameters/modes
%dir %attr(0755,root,root) /usr/share/marble-volume-keys/parameters/modes/ihf
%attr(0777,root,root) /usr/share/marble-volume-keys/parameters/modes/ihf/mainvolume
%attr(0644,root,root) /usr/share/marble-volume-keys/volume.qmap
%attr(0644,root,root) /usr/share/marble-volume-keys/x-maemo-match.table
%attr(0644,root,root) /usr/share/marble-volume-keys/x-maemo-route.table
%attr(0644,root,root) /usr/share/marble-volume-keys/x-maemo-sink-volume.table
%attr(0644,root,root) /usr/share/marble-volume-keys/x-maemo-stream-restore.table
