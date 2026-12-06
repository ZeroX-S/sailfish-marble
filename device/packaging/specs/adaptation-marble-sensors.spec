Name: adaptation-marble-sensors
Version: 1.0
Release: 1.marble1
Summary: Marble SLPI SSC and Sailfish sensor integration
License: BSD-3-Clause
AutoReqProv: no
Requires: adaptation-marble-hal-runtime
Requires: sensorfw-qt5

%description
Marble SLPI SSC and Sailfish sensor integration for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
