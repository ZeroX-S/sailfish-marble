Name: adaptation-marble-gnss
Version: 1.0
Release: 1.marble1
Summary: Marble private GNSS provider configuration
License: MIT
BuildArch: noarch
AutoReqProv: no
Requires: adaptation-marble-modem
Requires: geoclue-provider-hybris-binder

%description
Marble private GNSS provider configuration for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
