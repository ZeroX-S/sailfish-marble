Name: adaptation-marble-graphics
Version: 1.0
Release: 1.marble1
Summary: Marble native Mesa Turnip and Qt display integration
License: MIT AND LGPL-2.1-or-later
AutoReqProv: no
Requires: mesa-llvmpipe-libEGL
Requires: mesa-llvmpipe-libGLESv2
Requires: sailjail
Requires: qt5-qtdeclarative

%description
Marble native Mesa Turnip and Qt display integration for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%files -f %{marble_stage}/files/%{name}
