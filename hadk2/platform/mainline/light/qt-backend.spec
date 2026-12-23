%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: qt5-qtsensors-plugin-sensorfw
Version: 5.6.3+git4
Release: 1.6.6.jolla.marble1
Summary: Qt Sensors via SensorFW with timestamped first light readings on Marble
License: LGPL-2.1-with-Qt-Company-Qt-exception-1.1 OR LGPL-3.0-only
ExclusiveArch: aarch64
Requires: qt5-qtsensors = 5.6.3+git4-1.6.6.jolla
Requires: sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires: adaptation-marble-halium-sensors = 0.1-56

%description
The Sailfish 5.3.0.26 Qt backend with a fix for the ambient light channel.
Ignore empty snapshots and deliver the first sample on each subscription.

%install
install -Dm755 %{_sourcedir}/default.so %{buildroot}/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so

%files
%defattr(-,root,root,-)
/usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so
