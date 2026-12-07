Name: adaptation-marble-modem
Version: 1.0
Release: 5.marble1
Summary: Marble isolated modem TEE RFS radio and IMS runtime
License: LicenseRef-Marble-Modem
AutoReqProv: no
Requires: adaptation-marble-hal-runtime
Requires: ofono
Requires: ofono-binder-plugin
Requires: ofono-configs-binder
Requires: libgbinder-radio
Requires: libgbinder-tools

%description
Marble isolated modem TEE RFS radio and IMS runtime for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
