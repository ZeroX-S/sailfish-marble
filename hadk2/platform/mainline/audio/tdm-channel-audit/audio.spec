Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 10
Summary: Select the V9 speaker TDM output line for the Marble media endpoint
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
Retain the native9 stereo stream, clocks, topology and amplifier settings.
Set the V9 TDM DOUT lane and logical field lengths on the r56 speaker
endpoint. The root-only mode control allows previous behavior on the next
backend setup. No running audio service or module is restarted.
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
