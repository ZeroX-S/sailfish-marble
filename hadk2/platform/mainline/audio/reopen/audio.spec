Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 11
Summary: Isolate the Marble top speaker auxiliary TDM input on stereo media
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-audio = 0.1-56.6
Requires: adaptation-marble-halium-voicecall = 0.1-56.7
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Keep the native10 stereo transport. Select the AW88263S legacy ultrasonic
input mode for top Music on the synchronous media path. Preserve ordinary
left and right slots and report the existing stop-time interrupt reads.
No new hardware reads, clock changes, gain changes or service restarts.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
%defattr(-,root,root,-)
/etc/modprobe.d/91-marble-native-aw88263s.conf
/usr/share/marble-native-aw88263s
/usr/libexec/marble-native-aw88263s
/usr/lib/systemd/system/marble-halium-audio-prepare.service.d/99-aw88263s.conf
