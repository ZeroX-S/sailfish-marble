%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-sensor-inventory
Version: 0.1
Release: 1
Summary: Report Marble light and supported sensor channels to Sailfish OS
License: MIT
ExclusiveArch: aarch64
Requires: adaptation-marble-halium-sensors = 0.1-56
Requires: adaptation-marble-sensorfw-als = 0.15.3-3
Requires: sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires: hybris-libsensorfw-qt5-binder = 0.15.3-1.14.1.jolla
Requires: ssu-sysinfo
AutoReqProv: no

%description
Report the ambient light sensor to DeviceInfo. Match the SensorFW directory
selected by the Marble system unit. Leave Goodix and brightness settings
untouched.

%install
install -Dm644 %{_sourcedir}/60-marble-sensors.conf %{buildroot}/usr/share/marble-halium/sensors/sensorfw-config.d/60-marble-sensors.conf
install -Dm644 %{_sourcedir}/93-marble-light-hw-settings.ini %{buildroot}/usr/share/csd/settings.d/93-marble-light-hw-settings.ini

%files
%defattr(-,root,root,-)
/usr/share/marble-halium/sensors/sensorfw-config.d/60-marble-sensors.conf
/usr/share/csd/settings.d/93-marble-light-hw-settings.ini
