Name: adaptation-marble-nfc
Version: 1.0
Release: 1.marble1
Summary: Marble native PN54x transport for Sailfish NFC
License: BSD-3-Clause
AutoReqProv: no
Requires: nfcd
Requires: libnciplugin

%description
Marble native PN54x transport for Sailfish NFC for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
