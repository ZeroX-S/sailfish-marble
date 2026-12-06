Name: adaptation-marble-power
Version: 1.0
Release: 2.marble1
Summary: Marble WALT CPU governor and s2idle policy
License: MIT
AutoReqProv: no
Requires: systemd

%description
Marble WALT CPU governor and s2idle policy for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
