%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-halium-official-std
Version: 0.1
Summary: Marble hardware integration for the standard Sailfish LVM root and targets
License: GPL-2.0-only AND GPL-2.0-or-later
Group: Unspecified
Release: 21
AutoReqProv: no
Requires: adaptation-marble-halium-camera-viewfinder = 0.1-56.9.7
Requires: adaptation-marble-halium-hwc2-session >= 0.1-57
Requires: adaptation-marble-halium-ims = 0.1-56
Requires: adaptation-marble-halium-modem = 0.1-56
Requires: adaptation-marble-halium-voicecall >= 0.1-56.7
Requires: gstreamer1.0-libav
Requires: jolla-ambient-sound-theme
Requires: ngfd
Requires: systemd
Requires: usb-moded
Requires: util-linux
Provides: adaptation-marble-halium-official-std = 0.1-20
Provides: adaptation-marble-halium-official-std = 0.1-19
Conflicts: adaptation-marble-halium-devmode
Conflicts: adaptation-marble-halium-v9-ux
Conflicts: adaptation-marble-halium-wlan-uplink

%description
Connect the Marble adaptation to stock graphical and multi-user targets.
Provide Marble configfs setup for the stock USB mode daemon.

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"


%files
%defattr(-,root,root,-)
%attr(0644,root,root) /etc/connman/firewall.d/91-marble-usb-moded-firewall.conf
%attr(0644,root,root) /etc/dconf/db/vendor.d/90-marble-screen
%attr(0644,root,root) /etc/default/marble-hal-mounts
%attr(0644,root,root) /etc/hw-release
%attr(0644,root,root) /etc/marble-halium/codec2-software/android.conf
%attr(0644,root,root) /etc/marble-halium/codec2-software/vendor-audio.xml
%attr(0644,root,root) /etc/marble-halium/codec2-software/vendor.xml
%attr(0644,root,root) /etc/mce/90-marble.ini
%attr(0644,root,root) /etc/mce/91-marble-dt2w.conf
%attr(0644,root,root) /etc/mce/91-marble-dt2w.ini
%attr(0644,root,root) /etc/mce/92-marble-dt2w-scale.ini
%attr(0644,root,root) /etc/modprobe.d/90-marble-audio-overrides.conf
%attr(0644,root,root) /etc/modprobe.d/90-marble-btpower-manual.conf
%attr(0644,root,root) /etc/modprobe.d/90-marble-ir-quarantine.conf
%attr(0644,root,root) /etc/profile.d/90-marble-gst-aac.sh
%attr(0644,root,root) /etc/sailjail/applications/jolla-camera.desktop
%attr(0644,root,root) /etc/sailjail/permissions/MarbleCameraAac.permission
%attr(0777,root,root) /etc/systemd/system/alsa-restore.service
%attr(0777,root,root) /etc/systemd/system/alsa-state.service
%attr(0644,root,root) /etc/systemd/system/config.mount
%attr(0644,root,root) /etc/systemd/system/droid-hal-init.service.d/99-marble-official.conf
%attr(0777,root,root) /etc/systemd/system/graphical.target.wants/marble-ab-mark-successful.service
%attr(0644,root,root) /etc/systemd/system/marble-ab-mark-successful.service
%attr(0644,root,root) /etc/systemd/system/marble-dt2w.service
%attr(0644,root,root) /etc/systemd/system/marble-dt2w.service.d/90-mce-policy.conf
%attr(0644,root,root) /etc/systemd/system/marble-fingerprint-ready.path
%attr(0644,root,root) /etc/systemd/system/marble-fp-hal.service
%attr(0644,root,root) /etc/systemd/system/marble-hal-mounts.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-audio-prepare.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-battery.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-bluebinder.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-bluetooth-device.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-camera.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-camera.service.d/95-marble-camera-zoom.conf
%attr(0644,root,root) /etc/systemd/system/marble-halium-hwc2-prepare.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-hwc2-prepare.service.d/90-bounded-readiness.conf
%attr(0644,root,root) /etc/systemd/system/marble-halium-hwc2-session.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-modem.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-nfc-device.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-physical-radio@.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-sensor-hal.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-sensor-prepare.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-sensor-registry.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-torch.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-vibrator.service
%attr(0644,root,root) /etc/systemd/system/marble-halium-wlan-station.service
%attr(0644,root,root) /etc/systemd/system/marble-ims-ipv6-policy.service
%attr(0644,root,root) /etc/systemd/system/marble-ir.service
%attr(0644,root,root) /etc/systemd/system/marble-ir.service.d/90-quarantine.conf
%attr(0644,root,root) /etc/systemd/system/marble-official-ims.service
%attr(0777,root,root) /etc/systemd/system/marble-official-ims.service.wants/marble-ims-ipv6-policy.service
%attr(0644,root,root) /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf
%attr(0644,root,root) /etc/systemd/system/mount-android.service.d/99-marble-official.conf
%attr(0777,root,root) /etc/systemd/system/multi-user.target.wants/marble-halium-audio-prepare.service
%attr(0777,root,root) /etc/systemd/system/multi-user.target.wants/marble-ims-ipv6-policy.service
%attr(0777,root,root) /etc/systemd/system/multi-user.target.wants/marble-official-ims.service
%attr(0644,root,root) /etc/systemd/system/ofono.service.d/99-marble-official-ims.conf
%attr(0777,root,root) /etc/systemd/system/quota_nld.service
%attr(0644,root,root) /etc/systemd/system/sshd.service.d/90-marble-journal.conf
%attr(0644,root,root) /etc/systemd/system/start-user-session.service.d/95-marble-hwc2.conf
%attr(0644,root,root) /etc/systemd/system/usb-moded.service.d/90-marble-configfs.conf
%attr(0644,root,root) /etc/systemd/system/user@0.service.d/90-marble-no-root-manager.conf
%attr(0644,root,root) /etc/systemd/system/wpa_supplicant.service.d/91-marble-wifi-control.conf
%attr(0644,root,root) /etc/systemd/user/pulseaudio.service.d/99-marble-official-voicecall.conf
%attr(0644,root,root) /etc/systemd/user/pulseaudio.service.d/99-marble-ucm2.conf
%attr(0777,root,root) /etc/udev/rules.d/90-alsa-restore.rules
%attr(0777,root,root) /etc/udev/rules.d/90-alsa.rules
%attr(0644,root,root) /etc/udev/rules.d/90-marble-ucsi-data.rules
%attr(0644,root,root) /etc/usb-moded/60-marble-configfs.ini
%attr(0644,root,root) /etc/usb-moded/dyn-modes/00-marble-official-developer.ini
%attr(0644,root,root) /etc/usb-moded/dyn-modes/00-marble-official-mtp.ini
%attr(0644,root,root) /lib/udev/rules.d/90-marble-ucsi-data.rules
%attr(0644,root,root) /lib/udev/rules.d/95-marble-ufs-clkscale.rules
%attr(0777,root,root) /sbin/fsck
%attr(0755,root,root) /usr/bin/marble-voice-ctl
%attr(0777,root,root) /usr/lib/.build-id/83/4d002e686a756f8d56365b1df5d966c7de72e6
%attr(0777,root,root) /usr/lib/.build-id/93/bbc4f7584f462a40e3ffed380278f004bea2f6
%attr(0777,root,root) /usr/lib/.build-id/a4/af21775116330d98f8e520a5f0d510740745d1
%attr(0777,root,root) /usr/lib/.build-id/db/a7d671e84002b8ef5842c07c45192b78336a61
%attr(0644,root,root) /usr/lib/modules-load.d/80-marble-official.conf
%attr(0644,root,root) /usr/lib/systemd/user/booster-silica-media@jolla-camera.service.d/90-marble-aac.conf
%attr(0644,root,root) /usr/lib/systemd/user/booster-silica-media@jolla-camera.service.d/95-marble-camera-zoom.conf
%attr(0644,root,root) /usr/lib/systemd/user/ngfd.service.d/98-marble-camera-sound.conf
%attr(0755,root,root) /usr/libexec/marble-official/ab/marble-ab-mark-successful
%attr(0755,root,root) /usr/libexec/marble-official/assert-lv
%attr(0755,root,root) /usr/libexec/marble-official/busybox
%attr(0644,root,root) /usr/libexec/marble-official/camera/SHA256SUMS
%attr(0644,root,root) /usr/libexec/marble-official/camera/gstreamer-1.0/libgstdroid.so
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/SHA256SUMS
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/lib64/libcamera-base.so
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/lib64/libcamera-hal.so
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/lib64/libcamera.so
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/lib64/libcamera/ipa/ipa_softisp.so
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/lib64/libcamera/ipa/ipa_softisp.so.sign
%attr(0755,root,root) /usr/libexec/marble-official/camera/hal/runtime/libexec/libcamera/softisp_ipa_proxy
%attr(0644,root,root) /usr/libexec/marble-official/camera/hal/runtime/share/camera_hal.yaml
%attr(0755,root,root) /usr/libexec/marble-official/check-ucsi-data-host
%attr(0644,root,root) /usr/libexec/marble-official/ims/binder-ext-qti.so
%attr(0755,root,root) /usr/libexec/marble-official/ims/ims-ipv6-policy.sh
%attr(0755,root,root) /usr/libexec/marble-official/ims/marble-ims-datad-proxy
%attr(0755,root,root) /usr/libexec/marble-official/ims/prepare-imsrtp-arm64-policy.sh
%attr(0755,root,root) /usr/libexec/marble-official/ims/run-ims-with-qrtr
%attr(0755,root,root) /usr/libexec/marble-official/ims/start-official-ims.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-audio/prepare-sidecar-audio.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-battery/prepare.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-bluetooth/prepare.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-camera/start
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-dt2w/marble-dt2w
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-hwc2/probe-phone-kgsl.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-hwc2/start-sailfish-ui.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-hwc2/start-sidecar-hwc2-session.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-ir/marble-ir-load
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-modem/load-r55-ipa
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-modem/modem-start
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-nfc/prepare.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-physical-radio/phone-core-typec.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-physical-radio/phone-core-wlan.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-physical-radio/prepare-sidecar-radio.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-sensors/prepare-sidecar-sensors.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-sensors/start-sidecar-sensors.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-torch/torch-load
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-vibrator/start
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-wlan-station/check-control-ready.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-wlan-station/initialize-connman-storage.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-wlan-station/launch-android-wifi.sh
%attr(0755,root,root) /usr/libexec/marble-official/marble-halium-wlan-station/start-wifi-control.sh
%attr(0755,root,root) /usr/libexec/marble-official/mce/mce
%attr(0755,root,root) /usr/libexec/marble-official/mount-android
%attr(0755,root,root) /usr/libexec/marble-official/prepare-usb-configfs
%attr(0755,root,root) /usr/libexec/marble-official/start-android
%attr(0644,root,root) /usr/libexec/marble-official/voicecall/module-marble-voicecall.so
%attr(0644,root,root) /usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc
%attr(0644,root,root) /usr/share/marble-official/audio/modules/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-official/audio/modules/q6apm-dai.ko
%attr(0644,root,root) /usr/share/marble-official/audio/modules/q6apm-lpass-dais.ko
%attr(0644,root,root) /usr/share/marble-official/audio/modules/snd-soc-lpass-tx-macro.ko
%attr(0644,root,root) /usr/share/marble-official/audio/modules/snd-soc-sc8280xp.ko
%attr(0644,root,root) /usr/share/marble-official/audio/ucm2/Marble/HiFi.conf
%attr(0644,root,root) /usr/share/marble-official/audio/ucm2/Marble/Marble.conf
%attr(0777,root,root) /usr/share/marble-official/audio/ucm2/conf.d/sm8450/SM8475-Xiaomi-Marble.conf
%attr(0644,root,root) /usr/share/marble-official/audio/ucm2/ucm.conf
%attr(0644,root,root) /usr/share/marble-official/ngfd-data/sounds/jolla-ambient/index.theme
%attr(0644,root,root) /usr/share/marble-official/ngfd-data/sounds/jolla-ambient/stereo/camera_shutter.wav
%dir %attr(0755,root,root) /usr/share/marble-voice
%dir %attr(0755,root,root) /usr/share/marble-voice/routes
%attr(0644,root,root) /usr/share/marble-voice/routes/earpiece.bin
%attr(0644,root,root) /usr/share/marble-voice/routes/headset.bin
%attr(0644,root,root) /usr/share/marble-voice/routes/speaker.bin
%attr(0644,root,root) /usr/share/ssu/board-mappings.d/10-marble.ini
%attr(0664,root,root) /var/lib/marble-halium/hwc2/assets/evdev.ko
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/a730_sqe.fw
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/a730_zap.b00
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/a730_zap.b01
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/a730_zap.b02
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/a730_zap.mdt
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/firmware/gmu_gen70000.bin
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/msm_kgsl.ko
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/gpu/probe-device
%attr(0664,root,root) /var/lib/marble-halium/hwc2/assets/hwc2-hardware.sha256
%attr(0644,root,root) /var/lib/marble-halium/hwc2/assets/libsdedrm.so
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/nf_nat.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/nf_tables.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/nft_chain_nat.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/nft_ct.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/nft_masq.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/kernel/veth.ko
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libbsd.so.0
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libc.so.6
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libedit.so.2
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libgmp.so.10
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libjansson.so.4
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libmd.so.0
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libmnl.so.0
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libnftables.so.1
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libnftnl.so.11
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libtinfo.so.6
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/lib/libxtables.so.12
%attr(0755,root,root) /var/lib/marble-halium/wlan/assets/tools/loader
%attr(0755,root,root) /var/lib/marble-halium/wlan/assets/tools/nft
%attr(0644,root,root) /var/lib/marble-halium/wlan/assets/tools/nft.bin
