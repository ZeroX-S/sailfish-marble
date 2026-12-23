Name: adaptation-marble-native-aw88263s
Version: 0.1
Release: 9
Summary: Correct the PCM format payload length in the Marble AudioReach core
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
Backport Linux commit 394e1d6c5edeb9c48c7e550202c732763c061ccd on the
voice-capable AudioReach core. Preserve native8 TDM clocks, PCM lifecycle,
amplifiers, topology and existing userspace sound policy. Loaded next boot.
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
