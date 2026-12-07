Name: adaptation-marble-gnss
Version: 1.0
Release: 3.marble1
Summary: Marble private GNSS provider configuration
License: MIT
AutoReqProv: no
Requires: adaptation-marble-modem
Requires: geoclue-provider-hybris-binder
Requires: systemd

%description
Marble private GNSS provider configuration for Sailfish OS 5.3.0.22 on marble.

%install
mkdir -p "%{buildroot}"
cp -a "%{marble_stage}/payload/%{name}/." "%{buildroot}/"

%post
# Remove the exact v7 enablement left by the former radio-bound install rule.
if [ -L /etc/systemd/system/marble-radio-hal.service.wants/marble-geoclue@100000.service ]; then
    rm -f /etc/systemd/system/marble-radio-hal.service.wants/marble-geoclue@100000.service
fi
if [ "$1" -eq 1 ] || [ ! -e /etc/systemd/system/sockets.target.wants/marble-geoclue-bridge.socket ]; then
    /usr/bin/systemctl preset marble-geoclue-bridge.socket >/dev/null 2>&1 || :
fi

%preun
if [ "$1" -eq 0 ]; then
    /usr/bin/systemctl --no-reload disable --now marble-geoclue-bridge.socket >/dev/null 2>&1 || :
fi

%files -f %{marble_stage}/files/%{name}
