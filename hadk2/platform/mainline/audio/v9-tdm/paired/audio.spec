Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 8
Summary: Match Marble V9 TDM clock requests in PRM and on the DSP sink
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
Request the V9 inverted clock attribute on the 12.288 MHz Marble tertiary
TDM backend. Retain the native6 PCM, machine and amplifier modules. The
provider and DSP endpoint use the same polarity from each successful clock
prepare. Both drivers load during normal audio initialization on next boot.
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
