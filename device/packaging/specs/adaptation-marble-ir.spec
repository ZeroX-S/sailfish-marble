Name: adaptation-marble-ir
Version: 1.0
Release: 1.marble1
Summary: Marble SPI IR access policy
License: MIT
BuildArch: noarch
AutoReqProv: no
Requires: droid-hal-marble-kernel-modules

%description
Marble SPI IR access policy for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
