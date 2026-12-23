Name: adaptation-marble-sensorfw-als
Version: 0.15.3
Release: 1
Summary: Preserve the first real light sample and sensor timestamp on Marble
License: LGPL-2.1-only
Requires: sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires: hybris-libsensorfw-qt5-binder = 0.15.3-1.14.1.jolla
Requires: adaptation-marble-halium-sensors = 0.1-56
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Only sensorfwd sees the overlaid channel on its next normal start. It uses
the original Android binder service and adaptor. Preserve a real first
sample even at zero lux, reject unstamped placeholders, publish paired
time and value over D-Bus. This package never activates a sensor.
%install
install -Dm755 %{_sourcedir}/libalssensor-qt5.so %{buildroot}/usr/lib64/marble-als/libalssensor-qt5.so
install -Dm644 %{_sourcedir}/95-marble-als.conf %{buildroot}/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
%pre
set -eu
echo '2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so'|sha256sum -c -
echo 'c70338f803a49e6fdf2c3fb245d93f79f98330ba821751d7c03b9708bb7dcae3  /usr/lib64/libsensorfw-qt5.so.0'|sha256sum -c -
echo 'c74c5b4759dc8091dc1004bd66fb72b543bce37a44c9b27da64a43efe71f3aba  /usr/lib64/libsensordatatypes-qt5.so.1'|sha256sum -c -
%files
%defattr(-,root,root,-)
%dir /usr/lib64/marble-als
/usr/lib64/marble-als/libalssensor-qt5.so
/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
