%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-hadk2-dualboot
Version: 0.1
Summary: Parallel Marble hardware service helpers for the hadk2 kernel
License: GPL-2.0-only and other retained adaptation licenses
Group: Unspecified
Release: 23
AutoReqProv: no
Requires: adaptation-marble-halium-hwc2-session >= 0.1-57
Requires: adaptation-marble-init-policy = 0.1-1.current1
Requires: adaptation-marble-native-aw88263s = 0.1-11
Requires: iw
Requires: kernel-adaptation-halium-marble-hadk2 = 7.2.8-1

%description
Dispatch Marble hardware services by kernel release while retaining the
installed 7.2.8 payload and Wave 12D Android policy.

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"
%post
/sbin/depmod -a 7.2.8-marble-hadk2
if [ -r /etc/sailfish-release ] && [ -r /etc/ssu/ssu.ini ] && command -v ssu >/dev/null 2>&1; then
    sf_ver=$(awk -F= '$1=="VERSION_ID" { gsub(/"/, "", $2); print $2; exit }' /etc/sailfish-release)
    ssu_rel=$(awk -F= '$1=="release" { print $2; exit }' /etc/ssu/ssu.ini)
    if [ -n "$sf_ver" ] && { [ -z "$ssu_rel" ] || [ "$ssu_rel" = "latest" ]; }; then
        ssu re "$sf_ver" >/dev/null 2>&1 || :
        ssu ur >/dev/null 2>&1 || :
    fi
fi
# Wave 19B: limit the migration to the running system's root.
wave19b_migrate()
(
    export LC_ALL=C
    [ -d /run/systemd/system ] || exit 0
    live_root=$(stat -Lc '%d:%i' /proc/1/root) || exit 0
    [ "$(stat -c '%d:%i' /)" = "$live_root" ] || exit 0
    device=${live_root%:*}
    same_path()
    {
        [ ! -L "$1" ] && [ "$(readlink -f "$1")" = "$1" ] &&
            [ "$(stat -c '%d' "$1")" = "$device" ]
    }
    for p in / /usr /usr/lib /usr/lib/systemd /usr/lib/systemd/system /usr/libexec /usr/share /usr/share/licenses; do
        if [ -d "$p" ] && same_path "$p" && [ "$(stat -c '%u:%g' "$p")" = 501:20 ]; then
            chmod 0755 "$p" && chown 0:0 "$p" || exit 1
        fi
    done
    rpm -q filesystem >/dev/null || exit 1
    for p in /etc/mce/._91-marble-dt2w.conf /etc/mce/._91-marble-dt2w.ini /etc/modprobe.d/._90-marble-ir-quarantine.conf; do
        [ -f "$p" ] && same_path "$p" || continue
        magic=$(od -An -tx1 -N4 "$p") || exit 1
        [ "$(printf '%s' "$magic" | tr -d '[:space:]')" = 00051607 ] || continue
        if owner=$(rpm -qf "$p" 2>&1); then
            continue
        fi
        [ "$owner" = "file $p is not owned by any package" ] || exit 1
        rm -f -- "$p" || exit 1
    done
)
wave19b_migrate || echo 'Wave 19B rootfs hygiene migration needs review' >&2
[ -d /run/systemd/system ] && systemctl try-restart systemd-journald >/dev/null 2>&1 || :
if [ -d /run/systemd/system ]; then
    [ -e /sys/devices/platform/gpio-keys/disabled_keys ] && chmod 0444 /sys/devices/platform/gpio-keys/disabled_keys 2>/dev/null || :
    [ -w /sys/bus/platform/devices/smp2p-modem/power/wakeup ] && printf 'enabled\n' > /sys/bus/platform/devices/smp2p-modem/power/wakeup 2>/dev/null || :
    udevadm control --reload-rules >/dev/null 2>&1 || :
    sysctl -p /etc/sysctl.d/90-marble-zram.conf >/dev/null 2>&1 || :
    systemctl daemon-reload >/dev/null 2>&1 || :
    systemctl start marble-zram.service >/dev/null 2>&1 || :
fi
%postun
/sbin/depmod -a 7.2.8-marble-hadk2


%files
%defattr(-,root,root,-)
%attr(0644,root,root) /etc/depmod.d/10-marble-overrides.conf
%attr(0644,root,root) /etc/modprobe.d/95-marble-hadk2-camera-focus.conf
%attr(0644,root,root) /etc/sysctl.d/90-marble-zram.conf
%attr(0644,root,root) /etc/udev/rules.d/95-marble-gpio-keys-ro.rules
%attr(0644,root,root) /etc/udev/rules.d/96-marble-modem-wakeup.rules
%dir %attr(0755,root,root) /etc/systemd/journald.conf.d
%attr(0644,root,root) /etc/systemd/journald.conf.d/90-marble-sync.conf
%dir %attr(0755,root,root) /etc/systemd/system/saildroid-binder.service.d
%attr(0644,root,root) /etc/systemd/system/saildroid-binder.service.d/10-marble-after-quota.conf
%dir %attr(0755,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/cfg80211.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/qrtr-mhi.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/msm_kgsl.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/qcom_glink_smem.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/ath11k.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/ath11k_pci.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/ipa.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/q6prm-clocks.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/qcom-iris.ko
%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/snd-soc-sc8280xp.ko
%attr(0644,root,root) /usr/lib/systemd/system/droid-hal-init.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-ab-mark-successful.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-boot-history.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-hadk2-fastwake.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-audio-prepare.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-battery.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-bluebinder.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-bluetooth-device.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-camera.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-hwc2-prepare.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-hwc2-session.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-modem.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-nfc-device.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-physical-radio@.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-sensor-prepare.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-torch.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-vibrator.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-halium-wlan-station.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-ir.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-native-camera-focus.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-official-gnss.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-official-ims.service.d/zzzz-marble-hadk2-dual.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-zram.service
%attr(0755,root,root) /usr/lib/systemd/system/multi-user.target.wants/marble-hadk2-fastwake.service
/usr/lib/systemd/system/multi-user.target.wants/marble-zram.service
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/check-audio-ready
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/check-rootfs-hygiene
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/configure-fastwake
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/setup-zram
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/droid-hal-init-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/droid-hal-init-ExecStartPre0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/droid-hal-init-ExecStop0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/droid-hal-init-ExecStopPost0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-ab-mark-successful-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-boot-history-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-audio-prepare-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-audio-prepare-ExecStop0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-battery-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-bluebinder-ExecStartPost0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-bluetooth-device-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-bluetooth-device-ExecStop0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-camera-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-hwc2-prepare-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-hwc2-prepare-ExecStop0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-hwc2-session-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-modem-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-nfc-device-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-nfc-device-ExecStop0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-physical-radio@-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-sensor-prepare-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-sensor-prepare-ExecStartPre0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-sensor-prepare-ExecStopPost0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-torch-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-vibrator-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-halium-wlan-station-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-ir-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-native-camera-focus-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-official-gnss-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-official-ims-ExecStart0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/dispatch/marble-official-ims-ExecStopPost0
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/egl-probe-725
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-boot-history
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-boot-history/collect.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-battery
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-battery/prepare.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-hwc2
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-hwc2/prepare-marble-sde-atomic-sync.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/load-r55-ipa
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/modem-radio.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/modem-storage.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/prepare-qcril-arm64-policy.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-modem/stage-oem-tftp-rfs.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-wlan-station
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-halium-wlan-station/enter-android-wifi.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-kgsl-ready
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-kgsl-ready/prepare-sidecar-hwc2-lxc.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-kgsl-ready/probe-phone-kgsl.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-kgsl-ready/wait-gpu-ready.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-native-aw88263s
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-native-aw88263s/prepare-audio.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-native-camera-focus
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-native-camera-focus/prepare
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/assert-lv
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/gnss
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/gnss/start-gnss.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/ims
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/ims/prepare-imsrtp-arm64-policy.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/ims/start-official-ims.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-audio
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-audio/prepare-sidecar-audio.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-bluetooth
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-bluetooth/prepare.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-camera
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-camera/start
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2/probe-phone-kgsl.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-hwc2/start-sailfish-ui.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-ir
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-ir/marble-ir-load
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-nfc
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-nfc/prepare.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio/phone-core-typec.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio/phone-core-wlan.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-physical-radio/prepare-sidecar-radio.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-sensors
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-sensors/prepare-sidecar-sensors.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-torch
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-torch/torch-load
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-vibrator
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-vibrator/start
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/check-control-ready.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/initialize-connman-storage.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/launch-android-wifi.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-wlan-station/start-wifi-control.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-official/start-android
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-policy-launch
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-policy-launch/launcher.sha256
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-policy-launch/prepare.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-policy-launch/select.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-policy-launch/selected.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-startup
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-startup/prepare-graphics.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-startup/start-hwc2-session.sh
%dir %attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/camera
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/camera-body
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/camera.sha256
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/gnss.sha256
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/ims.sha256
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem.sha256
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/run
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/start-gnss.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/start-official-ims.sh
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/vibrator
%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/vibrator-body
%attr(0644,root,root) /usr/libexec/marble-hadk2-dual/prod/marble-supervise/vibrator.sha256
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/firmware.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/mixer.conf
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio/modules
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules.load
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/apr.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/lpasscc-sc8280xp.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/pdr_interface.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/pinctrl-lpass-lpi.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/pinctrl-sc8280xp-lpass-lpi.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/pinctrl-sm8450-lpass-lpi.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/q6apm-dai.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/q6apm-lpass-dais.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/q6prm-clocks.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/q6prm.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/qcom_pd_mapper.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/qcom_pdr_msg.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/qmi_helpers.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/regmap-sdw.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/slimbus.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-compress.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-pcm.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-q6apm.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-q6dsp-common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-aw88261.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-aw88395-lib.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-core.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-lpass-macro-common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-lpass-rx-macro.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-lpass-tx-macro.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-lpass-va-macro.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-lpass-wsa-macro.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-qcom-common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-qcom-sdw.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-sc8280xp.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-wcd-classh.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-wcd-common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-wcd-mbhc.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-wcd938x-sdw.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-soc-wcd938x.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd-timer.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/snd.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/soundcore.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/soundwire-bus.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/modules/soundwire-qcom.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio/ucm2
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/Marble
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/Marble/HiFi.conf
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/Marble/Marble.conf
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/conf.d
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/conf.d/sm8450
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/conf.d/sm8450/SM8475-Xiaomi-Marble.conf
%attr(0644,root,root) /usr/share/marble-hadk2-dual/audio/ucm2/ucm.conf
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/battery
%attr(0644,root,root) /usr/share/marble-hadk2-dual/battery/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/battery/kernel-module.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/battery/qcom_battmgr.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/bluetooth
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/SOURCE
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/bluetooth.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/bnep.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/ecc.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/ecdh_generic.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/hci_vhci.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/kernel-symbols
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/marble-btpower.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/bluetooth/rfcomm.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera
%attr(0600,root,root) /usr/share/marble-hadk2-dual/camera/SHA256SUMS
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/probe-android-camera3
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/probe-droidmedia-camera
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/probe-live-camera
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libc++_shared.so
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera-base.so
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera-hal.so
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera.so
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera/ipa
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera/ipa/ipa_softisp.so
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/lib64/libcamera/ipa/ipa_softisp.so.sign
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/libexec
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/libexec/libcamera
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/libexec/libcamera/softisp_ipa_proxy
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share/camera_hal.yaml
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share/libcamera
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share/libcamera/ipa
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share/libcamera/ipa/softisp
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/android-camera3/runtime/share/libcamera/ipa/softisp/uncalibrated.yaml
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/load.order
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/media-ctl
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/modules
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/camcc-sm8450.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/i2c-qcom-cci.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/imx355.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/mc.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/ov64b40.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/phy-qcom-mipi-csi2.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/qcom-camss.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/qcom-pm8008-regulator.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/qcom-pm8008.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/s5k3p9sp04.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/v4l2-async.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/v4l2-fwnode.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/videobuf2-common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/videobuf2-dma-sg.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/videobuf2-memops.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/videobuf2-v4l2.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/modules/videodev.ko
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/phone-android-camera3.sh
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/probe-sensor-controls
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/software-avc
%attr(0644,root,root) /usr/share/marble-hadk2-dual/camera/software-avc/SOURCE
%attr(0755,root,root) /usr/share/marble-hadk2-dual/camera/software-avc/set-codec-mount-readonly
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/focus
%attr(0644,root,root) /usr/share/marble-hadk2-dual/focus/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/focus/dw9768.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/focus/marble-focus-overlay.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/hwc2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/.r55-module.CiYF8P
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/evdev.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/a730_sqe.fw
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/a730_zap.b00
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/a730_zap.b01
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/a730_zap.b02
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/a730_zap.mdt
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/firmware/gmu_gen70000.bin
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/msm_kgsl.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/gpu/probe-device
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/hwc2-hardware.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/hwc2/libsdedrm.so
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/base.digest
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/binder.awk
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/board.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/candidate.sha256
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits.awk
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/bin
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/bin/on-post-data.sh.lines
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/bootstat.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/clean_scratch_files.rc.lines
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/hw
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/hw/init.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/hw/init.zygote64_32.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/hwservicemanager.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/init.halium.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/recovery-persist.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/system/etc/init/servicemanager.rc.lines
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/android.hardware.audio.service_64.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/android.hardware.boot@1.2-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/android.hardware.health@2.1-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ddr_training.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/dpmQmiMgr.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ffu.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ims_rtp_daemon.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/init.charge_logger.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/init.qti.display_boot.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/init.time_daemon.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ipa_fws.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ipacm-diag.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/ipacm.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/loc-launcher.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/mi_ric.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/minidump.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/netmgrd.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/qcrilNrd.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/qmipriod.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/slad.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.dpmd.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.qti.hardware.display.allocator-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.qti.hardware.display.composer-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.xiaomi.hardware.displayfeature@1.0-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.xiaomi.hardware.micharge@1.0-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.xiaomi.hardware.mimd@1.0-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor.xiaomi.hw.touchfeature@1.0-service.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vendor_flash_recovery.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/edits/vendor/etc/init/vndservicemanager.rc.lines
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/host.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/modes
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/output-modes
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/scope.conf
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/sdsp.awk
%attr(0644,root,root) /usr/share/marble-hadk2-dual/init-policy/stage.sh
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/ir
%attr(0644,root,root) /usr/share/marble-hadk2-dual/ir/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/ir/ir_spi.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/ir/modules.load
%attr(0644,root,root) /usr/share/marble-hadk2-dual/ir/rc_core.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/modem
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/modem-ipa
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/ipa-build-id.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/ipa.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/ipa.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/qcom_common.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/qcom_glink_smem.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem-ipa/qmi_helpers.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem/rmtfs_mem.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem/tipc-module.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/modem/tipc.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/nfc
%attr(0644,root,root) /usr/share/marble-hadk2-dual/nfc/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/nfc/imports
%attr(0644,root,root) /usr/share/marble-hadk2-dual/nfc/marble-nci.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/physical-radio
%attr(0644,root,root) /usr/share/marble-hadk2-dual/physical-radio/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/physical-radio/typec-modules.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/physical-radio/typec.tar.gz
%attr(0644,root,root) /usr/share/marble-hadk2-dual/physical-radio/wlan-modules.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/physical-radio/wlan.tar.gz
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors
%attr(0600,root,root) /usr/share/marble-hadk2-dual/sensors/SHA256SUMS
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/chroot-drop
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/fastrpc.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/firmware.sha256
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-bin
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-bin/hexagonrpcd
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-bin/ld-linux-aarch64.so.1
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-bin/libc.so.6
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-bin/libhexagonrpc.so.0.5
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/lightSensorConfig.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/qsh_camera.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_bmi26x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_irq.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_power_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_sx933x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sm7475_tcs3701.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_amd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_amd_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_aod.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_aont.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_cm.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_collision_detection.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_device_orient.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_dpc.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_fmv.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_geomag_rv.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_gyro_cal.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_nonui.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_rmd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_sar_algo.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_sar_algo_1.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_smd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_tilt_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sns_tilt_to_wake.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/sx933x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/config/tcs3701.json
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/lightSensorConfig.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/qsh_camera.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_bmi26x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_irq.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_lsm6dso_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_power_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_qmc6308_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_sx933x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sm7475_tcs3701.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_amd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_amd_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_aod.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_aont.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_cm.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_collision_detection.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_device_orient.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_dpc.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_fmv.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_geomag_rv.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_gyro_cal.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_nonui.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_rmd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_sar_algo.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_sar_algo_1.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_smd.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_tilt_sw_disabled.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sns_tilt_to_wake.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/sx933x_0.json
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/config/tcs3701.json
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.accel
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.accel.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.gyro
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.gyro.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.md
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.md.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.temp
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0.temp.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state.crt_cfg
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_crt_state.crt_gain
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_ois_config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_ois_config.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.accel.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.gyro.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.md
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.md.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.orient
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/bmi26x_0_platform.temp.fac_cal.scale
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.accel
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.accel.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.gyro
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.gyro.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.md
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.md.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.temp
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0.temp.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.accel.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.bias_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.gyro.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.md
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.md.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.orient
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.placement
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/lsm6dso_0_platform.temp.fac_cal.scale
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/oem_collision_detection
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/oem_collision_detection.params
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/power
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/power.island
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/power.mcps
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0.mag.config_2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2.bias
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.mag.fac_cal_2.corr_mat
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.orient
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/qmc630x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo.params
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo.params_reg2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo.params_step
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo_1
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params_reg2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sar_algo_1.params_step
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sensors_registry
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_amd
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_aod
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_aod.params
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_aont
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_cm
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_device_orient_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_device_orient_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_dpc
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_fmv_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_fmv_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_geomag_rv
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_geomag_rv.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_gyro_cal_config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_irq
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_nonui
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_nonui.packParams
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_nonui.params
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_reg_config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_rmd
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_smd
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_tilt
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sns_tilt_to_wake
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0.sar
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0.sar.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.offset
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.offset_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.placement
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.register_config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.register_config_2
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.reserve
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/sx933x_0_platform.thresh
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701.als
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701.als.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701.def_config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701.prox
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701.prox.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.ch_fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.ch_fac_cal_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.als.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.coefficient
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.config
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox.fac_cal
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox.fac_cal_original
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/registry/tcs3701_platform.prox_cal_offset
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/registry/sns_reg_version
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/sensors/sns_reg.conf
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/hw_platform
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/platform_subtype
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/platform_subtype_id
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/platform_version
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/revision
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/registry-seed/socinfo/soc_id
%attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/run-sensor-with-qrtr
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/sensors/sensorfw-config.d
%attr(0644,root,root) /usr/share/marble-hadk2-dual/sensors/sensorfw-config.d/60-marble-sensors.conf
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/torch
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/led-class-flash.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/leds-qcom-flash.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/mc.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/v4l2-async.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/v4l2-flash-led-class.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/torch/videodev.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/vibrator
%attr(0644,root,root) /usr/share/marble-hadk2-dual/vibrator/50-droid-vibrator.ini
%attr(0600,root,root) /usr/share/marble-hadk2-dual/vibrator/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/vibrator/kernel-symbols
%attr(0644,root,root) /usr/share/marble-hadk2-dual/vibrator/libc++_shared.so
%attr(0644,root,root) /usr/share/marble-hadk2-dual/vibrator/libngfd_droid-vibrator.so
%attr(0755,root,root) /usr/share/marble-hadk2-dual/vibrator/marble-android-vibrator
%attr(0755,root,root) /usr/share/marble-hadk2-dual/vibrator/phone-vibrator-probe.sh
%attr(0644,root,root) /usr/share/marble-hadk2-dual/vibrator/qcom-spmi-haptics.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/voice
%attr(0644,root,root) /usr/share/marble-hadk2-dual/voice/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-hadk2-dual/voice/q6apm-dai.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/voice/q6apm-lpass-dais.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/voice/snd-soc-lpass-tx-macro.ko
%attr(0644,root,root) /usr/share/marble-hadk2-dual/voice/snd-soc-sc8280xp.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan
%attr(0644,root,root) /usr/share/marble-hadk2-dual/wlan/BUILD-INPUTS.sha256
%attr(0644,root,root) /usr/share/marble-hadk2-dual/wlan/SHA256SUMS
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/check-control-ready.sh
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/enter-android-wifi.sh
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/initialize-connman-storage.sh
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/launch-android-wifi.sh
%attr(0644,root,root) /usr/share/marble-hadk2-dual/wlan/marble_wlan_state.ko
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/run-android-wifi
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/start-wifi-control.sh
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/v9-wifi-profile
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/wifi-connman-controller
%attr(0755,root,root) /usr/share/marble-hadk2-dual/wlan/wpa_supplicant
%dir %attr(0755,root,root) /usr/share/marble-native-aw88263s-hadk2
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/SHA256SUMS
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/q6apm-dai.ko
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/q6apm-lpass-dais.ko
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/q6prm-clocks.ko
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/snd-q6apm.ko
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/snd-soc-aw88261.ko
%attr(0644,root,root) /usr/share/marble-native-aw88263s-hadk2/snd-soc-sc8280xp.ko
%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/diag
%attr(0644,root,root) /usr/share/marble-hadk2-dual/diag/gunyah_wdt.ko
