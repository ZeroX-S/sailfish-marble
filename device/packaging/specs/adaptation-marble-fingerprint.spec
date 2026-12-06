Name: adaptation-marble-fingerprint
Version: 1.0
Release: 2.marble1
Summary: Marble Goodix Gatekeeper and KeyMint runtime
License: MIT
AutoReqProv: no
Requires: adaptation-marble-hal-runtime
Requires: sailfish-fpd
Requires: sailfish-fpd-slave-binder

%description
Marble Goodix Gatekeeper and KeyMint runtime for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
