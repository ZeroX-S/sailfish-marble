Name: marble-flashlight
Version: 1.0
Release: 1
Summary: PM8350C backend for the Sailfish flashlight provider
License: Apache-2.0
Provides: sailfish-flashlight-provider
Conflicts: droidmedia-flashlight
Requires: libresourceqt-qt5
Requires: qt5-qtcore
Requires: qt5-qtdbus
Source0: marble-flashlight
Source1: org.sailfish.flashlight.provider.service
%description
D-Bus activated Top Menu flashlight using Sailfish resource policy and the two
Marble PM8350C torch channels.
%prep
%build
%install
mkdir -p %{buildroot}%{_bindir} %{buildroot}%{_datadir}/dbus-1/services
install -m 0755 %{SOURCE0} %{buildroot}%{_bindir}/marble-flashlight
install -m 0644 %{SOURCE1} %{buildroot}%{_datadir}/dbus-1/services/
%files
%{_bindir}/marble-flashlight
%{_datadir}/dbus-1/services/org.sailfish.flashlight.provider.service
