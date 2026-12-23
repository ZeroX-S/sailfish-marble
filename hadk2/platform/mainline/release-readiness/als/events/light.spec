%global _build_id_links none
%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-sensorfw-als
Version: 0.15.3
Release: %{als_revision}
Summary: Marble light event snapshots for SensorFW and Qt
License: LGPL-2.1-only
Requires: sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires: hybris-libsensorfw-qt5-binder = 0.15.3-1.14.1.jolla
Requires: qt5-qtsensors = 5.6.3+git4-1.6.6.jolla
Requires: qt5-qtsensors-plugin-sensorfw = 5.6.3+git4-1.6.6.jolla
Requires: adaptation-marble-halium-sensors = %{sensors_revision}
%if 0%{?hadk2}
Requires: kernel-uname-r(7.2.8-marble-hadk2)
%endif
AutoProv: no

%description
Replaces the private light channel on the next SensorFW service start.
Keeps the selected Binder adaptor. Adds a separately staged Qt sensor backend
for explicitly scoped testing. There is no global application plugin change,
automatic service activation or override of the original RPM-owned libraries.

%install
install -Dm755 %{_sourcedir}/libalssensor-qt5.so %{buildroot}/usr/lib64/marble-als/libalssensor-qt5.so
install -Dm755 %{_sourcedir}/libqtsensors_sensorfw.so %{buildroot}/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
install -Dm644 %{_sourcedir}/95-marble-als.conf %{buildroot}/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf

%pre
set -eu
echo '2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so'|sha256sum -c -
echo 'c70338f803a49e6fdf2c3fb245d93f79f98330ba821751d7c03b9708bb7dcae3  /usr/lib64/libsensorfw-qt5.so.0'|sha256sum -c -
echo 'c74c5b4759dc8091dc1004bd66fb72b543bce37a44c9b27da64a43efe71f3aba  /usr/lib64/libsensordatatypes-qt5.so.1'|sha256sum -c -
echo 'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820  /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'|sha256sum -c -
%files
%defattr(-,root,root,-)
/usr/lib64/marble-als
/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
