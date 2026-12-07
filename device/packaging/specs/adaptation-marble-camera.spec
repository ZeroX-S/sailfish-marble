Name: adaptation-marble-camera
Version: 1.0
Release: 6.marble1
Summary: Marble Camera3 Capture v3 and socket activation
License: MIT AND LGPL-2.1-or-later AND BSD-2-Clause
AutoReqProv: no
Requires: adaptation-marble-hal-runtime
Requires: jolla-camera
Requires: gstreamer1.0

%description
Marble Camera3 Capture v3 and socket activation for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
