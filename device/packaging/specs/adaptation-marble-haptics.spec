Name: adaptation-marble-haptics
Version: 1.0
Release: 2.marble1
Summary: Marble FF memless feedback and Sailfish profile
License: LGPL-2.1-or-later
AutoReqProv: no
Requires: ngfd

%description
Marble FF memless feedback and Sailfish profile for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
