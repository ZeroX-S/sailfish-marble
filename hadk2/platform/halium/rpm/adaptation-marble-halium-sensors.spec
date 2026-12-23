Name:           adaptation-marble-halium-sensors
Version:        0.1
Release:        5
Summary:        Marble Sensors HAL startup for the Sailfish sidecar
License:        GPL-2.0-only AND LGPL-2.1-or-later
Source0:        %{name}-%{version}.tar.gz
ExclusiveArch:  aarch64
Requires:       adaptation-marble-halium-hwc2-session
Requires:       adaptation-marble-halium-physical-radio
Requires:       hybris-libsensorfw-qt5-binder
Requires:       qt5-qtsensors-plugin-sensorfw

# Preserve the kernel module and the registry executables covered by the manifest.
%global __strip /bin/true

%description
Start the Marble sensor DSP registry and Android Sensors HAL, then expose
its sensors through Sailfish SensorFW.

%prep
%setup -q

%install
export COPYFILE_DISABLE=1
metadata=$(find assets \( -name '._*' -o -name '.DS_Store' \) -print)
test -z "$metadata"
install -d %{buildroot}/usr/share/marble-halium/sensors
cp -R assets/. %{buildroot}/usr/share/marble-halium/sensors/
install -d %{buildroot}/usr/share/marble-halium/sensors/sensorfw-config.d
install -d %{buildroot}/lib/firmware
cp -R firmware/. %{buildroot}/lib/firmware/
for script in prepare-sidecar-sensors.sh start-sidecar-sensors.sh; do
    install -D -m 0755 "$script" "%{buildroot}/usr/libexec/marble-halium-sensors/$script"
done
for unit in marble-halium-sensor-prepare.service marble-halium-sensor-registry.service marble-halium-sensor-hal.service; do
    install -D -m 0644 "$unit" "%{buildroot}/usr/lib/systemd/system/$unit"
done
install -D -m 0644 97-marble-sensor-prepare.conf %{buildroot}/usr/lib/systemd/system/droid-hal-init.service.d/97-marble-sensor-prepare.conf
install -D -m 0644 90-marble-sensor-hal.conf %{buildroot}/usr/lib/systemd/system/sensorfwd.service.d/90-marble-sensor-hal.conf
install -d %{buildroot}/usr/lib/systemd/system/marble-halium-development.target.wants
ln -s ../sensorfwd.service %{buildroot}/usr/lib/systemd/system/marble-halium-development.target.wants/sensorfwd.service
install -D -m 0644 sensord-hybris.conf %{buildroot}/etc/sensorfw/primaryuse.conf
install -D -m 0644 Sensors.conf %{buildroot}/etc/xdg/QtProject/Sensors.conf

%files
%defattr(-,root,root,-)
%config(noreplace) /etc/sensorfw/primaryuse.conf
%config(noreplace) /etc/xdg/QtProject/Sensors.conf
/lib/firmware/qcom/sm8475/xiaomi/marble/slpi*
/usr/libexec/marble-halium-sensors
/usr/lib/systemd/system/marble-halium-sensor-prepare.service
/usr/lib/systemd/system/marble-halium-sensor-registry.service
/usr/lib/systemd/system/marble-halium-sensor-hal.service
/usr/lib/systemd/system/droid-hal-init.service.d/97-marble-sensor-prepare.conf
/usr/lib/systemd/system/sensorfwd.service.d/90-marble-sensor-hal.conf
/usr/lib/systemd/system/marble-halium-development.target.wants/sensorfwd.service
/usr/share/marble-halium/sensors
