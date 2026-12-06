Name: adaptation-marble-hal-runtime
Version: 1.0
Release: 1.marble1
Summary: Marble Android HAL private mounts and binder runtime
License: MIT
AutoReqProv: no
Requires: systemd
Requires: device-mapper
Requires: util-linux
Requires: droid-hal-marble-kernel-modules

%description
Marble Android HAL private mounts and binder runtime for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
