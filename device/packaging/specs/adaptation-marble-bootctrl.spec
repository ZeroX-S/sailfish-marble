Name: adaptation-marble-bootctrl
Version: 1.0
Release: 1.marble1
Summary: Marble A/B successful-boot reporting
License: MIT
AutoReqProv: no
Requires: systemd

%description
Marble A/B successful-boot reporting for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
