Name: adaptation-marble-halium-pulseaudio-dbus
Version: 0.1
Release: 54.1
Summary: PulseAudio D-Bus socket for Marble ngfd
License: GPL-2.0-only
BuildArch: noarch
Requires: adaptation-marble-halium-audio
Requires: pulseaudio >= 17
Source0: 90-marble-dbus-protocol.pa
Source1: 97-marble-pulse-dbus.conf

%description
Enable the per-user PulseAudio D-Bus protocol used by ngfd on Marble.

%prep
%build
%install
install -D -m 0644 %{SOURCE0} %{buildroot}%{_sysconfdir}/pulse/default.pa.d/90-marble-dbus-protocol.pa
install -D -m 0644 %{SOURCE1} %{buildroot}%{_prefix}/lib/systemd/user/ngfd.service.d/97-marble-pulse-dbus.conf

%files
%defattr(-,root,root,-)
%config(noreplace) %{_sysconfdir}/pulse/default.pa.d/90-marble-dbus-protocol.pa
%{_prefix}/lib/systemd/user/ngfd.service.d/97-marble-pulse-dbus.conf
