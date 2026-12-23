%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-halium-sensors
Version: 0.1
Summary: Marble Sensors HAL startup for the Sailfish sidecar
License: GPL-2.0-only AND LGPL-2.1-or-later
Group: Unspecified
Release: 57
AutoReqProv: no
Requires: /bin/sh
Requires: adaptation-marble-halium-hwc2-session
Requires: adaptation-marble-halium-physical-radio
Requires: config(adaptation-marble-halium-sensors) = 0.1-56
Requires: hybris-libsensorfw-qt5-binder
Requires: ld-linux-aarch64.so.1()(64bit)
Requires: ld-linux-aarch64.so.1(GLIBC_2.17)(64bit)
Requires: ld-linux-aarch64.so.1(GLIBC_PRIVATE)(64bit)
Requires: libc.so.6()(64bit)
Requires: libc.so.6(GLIBC_2.17)(64bit)
Requires: libc.so.6(GLIBC_2.33)(64bit)
Requires: libc.so.6(GLIBC_2.34)(64bit)
Requires: libhexagonrpc.so.0.5()(64bit)
Requires: qt5-qtsensors-plugin-sensorfw
Requires: rtld(GNU_HASH)
Provides: adaptation-marble-halium-sensors = 0.1-56
Provides: config(adaptation-marble-halium-sensors) = 0.1-56
Provides: ld-linux-aarch64.so.1()(64bit)
Provides: ld-linux-aarch64.so.1(GLIBC_2.17)(64bit)
Provides: ld-linux-aarch64.so.1(GLIBC_2.34)(64bit)
Provides: ld-linux-aarch64.so.1(GLIBC_2.35)(64bit)
Provides: ld-linux-aarch64.so.1(GLIBC_PRIVATE)(64bit)
Provides: libc.so.6()(64bit)
Provides: libc.so.6(GLIBC_2.17)(64bit)
Provides: libc.so.6(GLIBC_2.18)(64bit)
Provides: libc.so.6(GLIBC_2.22)(64bit)
Provides: libc.so.6(GLIBC_2.23)(64bit)
Provides: libc.so.6(GLIBC_2.24)(64bit)
Provides: libc.so.6(GLIBC_2.25)(64bit)
Provides: libc.so.6(GLIBC_2.26)(64bit)
Provides: libc.so.6(GLIBC_2.27)(64bit)
Provides: libc.so.6(GLIBC_2.28)(64bit)
Provides: libc.so.6(GLIBC_2.29)(64bit)
Provides: libc.so.6(GLIBC_2.30)(64bit)
Provides: libc.so.6(GLIBC_2.31)(64bit)
Provides: libc.so.6(GLIBC_2.32)(64bit)
Provides: libc.so.6(GLIBC_2.33)(64bit)
Provides: libc.so.6(GLIBC_2.34)(64bit)
Provides: libc.so.6(GLIBC_2.35)(64bit)
Provides: libc.so.6(GLIBC_2.36)(64bit)
Provides: libc.so.6(GLIBC_2.38)(64bit)
Provides: libc.so.6(GLIBC_2.39)(64bit)
Provides: libc.so.6(GLIBC_ABI_DT_RELR)(64bit)
Provides: libc.so.6(GLIBC_PRIVATE)(64bit)
Provides: libhexagonrpc.so.0.5()(64bit)

%description
Start the Marble sensor DSP registry and Android Sensors HAL, then expose
its sensors through Sailfish SensorFW.

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"


%files
%defattr(-,root,root,-)
%config(noreplace) %attr(0644,root,root) /etc/sensorfw/primaryuse.conf
%config(noreplace) %attr(0644,root,root) /etc/xdg/QtProject/Sensors.conf
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b00
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b01
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b02
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b03
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b04
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b05
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b06
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b07
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b08
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b09
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b10
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b11
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b12
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b13
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b14
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b15
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b16
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b17
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b18
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b19
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b20
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b21
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.b23
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpi2.mdt
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpir.jsn
%attr(0644,root,root) /lib/firmware/qcom/sm8475/xiaomi/marble/slpius.jsn
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/34
%artifact %attr(0777,root,root) /usr/lib/.build-id/34/5abad84f89835d724f49349b1a6b92c6ad4ba3
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/78
%artifact %attr(0777,root,root) /usr/lib/.build-id/78/e97d2e77632ec644887318e7bd4fafe39338e6
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/81
%artifact %attr(0777,root,root) /usr/lib/.build-id/81/27f962e6d4ef7db5924064e2cd7f889c5375a5
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/a2
%artifact %attr(0777,root,root) /usr/lib/.build-id/a2/012fad6559f4d5751dd84ac69a93fc6dfabee5
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/af
%artifact %attr(0777,root,root) /usr/lib/.build-id/af/bcb8e525e2026a7dbf410d3afe55205f33cb27
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/e8
%artifact %attr(0777,root,root) /usr/lib/.build-id/e8/13e1de2427d58ab6b2cc2a9c17178ae0d31038
%attr(0644,root,root) /usr/lib/systemd/system/droid-hal-init.service.d/97-marble-sensor-prepare.conf
%attr(0777,root,root) /usr/lib/systemd/system/marble-halium-development.target.wants/sensorfwd.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-sensor-hal.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-sensor-prepare.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-sensor-registry.service
%attr(0644,root,root) /usr/lib/systemd/system/sensorfwd.service.d/90-marble-sensor-hal.conf
%dir %attr(0755,root,root) /usr/libexec/marble-halium-sensors
%attr(0755,root,root) /usr/libexec/marble-halium-sensors/prepare-sidecar-sensors.sh
%attr(0755,root,root) /usr/libexec/marble-halium-sensors/start-sidecar-sensors.sh
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors
%attr(0644,root,root) /usr/share/marble-halium/sensors/SHA256SUMS
%attr(0755,root,root) /usr/share/marble-halium/sensors/chroot-drop
%attr(0644,root,root) /usr/share/marble-halium/sensors/fastrpc.ko
%attr(0644,root,root) /usr/share/marble-halium/sensors/firmware.sha256
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-bin
%attr(0755,root,root) /usr/share/marble-halium/sensors/registry-bin/hexagonrpcd
%attr(0755,root,root) /usr/share/marble-halium/sensors/registry-bin/ld-linux-aarch64.so.1
%attr(0755,root,root) /usr/share/marble-halium/sensors/registry-bin/libc.so.6
%attr(0755,root,root) /usr/share/marble-halium/sensors/registry-bin/libhexagonrpc.so.0.5
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/lightSensorConfig.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/qsh_camera.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_bmi26x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_irq.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_power_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_sx933x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sm7475_tcs3701.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_amd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_amd_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_aod.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_aont.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_cm.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_collision_detection.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_device_orient.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_dpc.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_fmv.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_geomag_rv.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_gyro_cal.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_nonui.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_rmd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_sar_algo.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_sar_algo_1.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_smd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_tilt_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sns_tilt_to_wake.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/sx933x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/config/tcs3701.json
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/lightSensorConfig.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/qsh_camera.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_bmi26x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_irq.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_power_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_sx933x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sm7475_tcs3701.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_amd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_amd_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_aod.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_aont.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_cm.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_collision_detection.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_device_orient.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_dpc.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_fmv.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_geomag_rv.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_gyro_cal.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_nonui.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_rmd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_sar_algo.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_sar_algo_1.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_smd.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_tilt_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sns_tilt_to_wake.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/sx933x_0.json
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/config/tcs3701.json
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.accel
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.accel.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.gyro
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.gyro.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.md
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.md.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.temp
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0.temp.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state.crt_cfg
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state.crt_gain
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_ois_config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_ois_config.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.md
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.md.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.orient
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal.scale
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.accel
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.accel.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.gyro
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.gyro.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.md
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.md.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.temp
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.temp.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.md
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.md.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.orient
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.placement
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal.scale
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/oem_collision_detection
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/oem_collision_detection.params
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/power
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/power.island
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/power.mcps
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag.config_2
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2.bias
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2.corr_mat
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.orient
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo.params
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo.params_reg2
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo.params_step
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo_1
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params_reg2
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params_step
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sensors_registry
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_amd
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_aod
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_aod.params
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_aont
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_cm
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_device_orient_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_device_orient_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_dpc
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_fmv_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_fmv_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_geomag_rv
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_geomag_rv.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_gyro_cal_config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_irq
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_nonui
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_nonui.packParams
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_nonui.params
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_reg_config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_rmd
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_smd
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_tilt
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sns_tilt_to_wake
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0.sar
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0.sar.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.offset
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.offset_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.register_config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.register_config_2
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.reserve
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.thresh
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701.als
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701.als.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701.def_config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701.prox
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701.prox.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.ch_fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.ch_fac_cal_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.coefficient
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.config
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox.fac_cal
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox.fac_cal_original
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox_cal_offset
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/registry/sns_reg_version
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/sensors/sns_reg.conf
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/hw_platform
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/platform_subtype
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/platform_subtype_id
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/platform_version
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/revision
%attr(0644,root,root) /usr/share/marble-halium/sensors/registry-seed/socinfo/soc_id
%attr(0755,root,root) /usr/share/marble-halium/sensors/run-sensor-with-qrtr
%dir %attr(0755,root,root) /usr/share/marble-halium/sensors/sensorfw-config.d
