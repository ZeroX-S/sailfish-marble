Name: adaptation-marble-bluetooth
Version: 1.0
Release: 1.marble1
Summary: Marble Qualcomm Bluetooth HIDL transport
License: BSD-3-Clause
AutoReqProv: no
Requires: adaptation-marble-hal-runtime
Requires: bluez5

%description
Marble Qualcomm Bluetooth HIDL transport for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
