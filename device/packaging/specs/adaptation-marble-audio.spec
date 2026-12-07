Name: adaptation-marble-audio
Version: 1.0
Release: 3.marble1
Summary: Marble AudioReach UCM and PulseAudio call routing
License: LicenseRef-Marble-AudioReach
AutoReqProv: no
Requires: alsa-lib
Requires: pulseaudio

%description
Marble AudioReach UCM and PulseAudio call routing for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
