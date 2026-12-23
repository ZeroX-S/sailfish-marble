%global _build_id_links none
%global debug_package %{nil}
%global __os_install_post %{nil}
Name: adaptation-marble-sensorfw-als
Version: 0.15.3
Release: %{als_revision}
Summary: First light samples for Marble SensorFW and MCE
License: LGPL-2.1-only
Requires: sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires: hybris-libsensorfw-qt5-binder = 0.15.3-1.14.1.jolla
Requires: qt5-qtsensors = 5.6.3+git4-1.6.6.jolla
Requires: qt5-qtsensors-plugin-sensorfw = 5.6.3+git4-1.6.6.jolla
Requires: mce = 1.122.7-1.43.1.jolla
Requires: adaptation-marble-halium-official-std = %{board_revision}
Requires: adaptation-marble-halium-sensors = %{sensors_revision}
%if 0%{?hadk2}
Requires: kernel-uname-r(7.2.8-marble-hadk2)
%endif
Requires(pre): sensorfw-qt5 = 0.15.3-1.18.1.jolla
Requires(pre): qt5-qtsensors-plugin-sensorfw = 5.6.3+git4-1.6.6.jolla
Requires(pre): mce = 1.122.7-1.43.1.jolla
Requires(pre): adaptation-marble-halium-official-std = %{board_revision}
AutoProv: no

%description
Keep the Binder adaptor and the device-specific Goodix coordinate scale.
Ignore uninitialized ALS snapshots while accepting zero lux events. Use a
private MCE executable at the next service start. The Qt plugin remains
available for explicit process-level testing only. No service restart,
default Qt override, sensor reader or test module is included.

%install
install -Dm755 %{_sourcedir}/libalssensor-qt5.so %{buildroot}/usr/lib64/marble-als/libalssensor-qt5.so
install -Dm755 %{_sourcedir}/libqtsensors_sensorfw.so %{buildroot}/usr/lib64/marble-als/qt5/plugins/sensors/libqtsensors_sensorfw.so
install -Dm644 %{_sourcedir}/95-marble-als.conf %{buildroot}/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
install -Dm755 %{_sourcedir}/mce-private %{buildroot}/usr/libexec/marble-als/mce
install -Dm644 %{_sourcedir}/99-marble-light.conf %{buildroot}/usr/lib/systemd/system/mce.service.d/99-marble-light.conf

%pre
set -eu
echo '2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c  /usr/lib64/sensord-qt5/libalssensor-qt5.so'|sha256sum -c -
echo 'c70338f803a49e6fdf2c3fb245d93f79f98330ba821751d7c03b9708bb7dcae3  /usr/lib64/libsensorfw-qt5.so.0'|sha256sum -c -
echo 'c74c5b4759dc8091dc1004bd66fb72b543bce37a44c9b27da64a43efe71f3aba  /usr/lib64/libsensordatatypes-qt5.so.1'|sha256sum -c -
echo 'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820  /usr/lib64/qt5/plugins/sensors/libqtsensors_sensorfw.so'|sha256sum -c -
echo '6b08c959dc9437467d5d0585c889a6a9d261ad1468c1ea038882d09f4a9da482  /usr/lib/systemd/system/mce.service'|sha256sum -c -
echo 'bb663ece77d66a47703754abfa764dfa216b46513141c6a29e46ea85d15f9e45  /usr/lib64/mce/modules/filter-brightness-als.so'|sha256sum -c -
echo '0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /usr/libexec/marble-official/mce/mce'|sha256sum -c -
echo 'dd535bd3fad3bc118f1acc675eb4cb252f4eaa3cf36a489f33483860281b1100  /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf'|sha256sum -c -
echo 'bc59a4c980dcad732b56533a973f53f089b2774ebb87fb65d9d3e0cdb2875092  /etc/mce/92-marble-dt2w-scale.ini'|sha256sum -c -
%files
%defattr(-,root,root,-)
/usr/lib64/marble-als
/usr/libexec/marble-als
/usr/lib/systemd/system/sensorfwd.service.d/95-marble-als.conf
/usr/lib/systemd/system/mce.service.d/99-marble-light.conf
