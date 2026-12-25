%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-halium-fingerprint
Version: 0.1
Summary: Marble Goodix fingerprint userspace and modules
License: Multiple
Group: Unspecified
Release: 56.10
AutoReqProv: no
Requires: /bin/sh
Requires: device-mapper
Requires: kmod
Requires: sailfish-fpd
Requires: sailfish-fpd-slave-binder
Requires: systemd
Requires: util-linux
Requires: sailfish-devicelock-fpd
Provides: adaptation-marble-halium-fingerprint = 0.1-56.8
Provides: adaptation-marble-halium-fingerprint = 0.1-56.9

%description
Marble Goodix fingerprint userspace and modules

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"
%post
# Remove only the compatibility links installed by 56.7.
dir=/lib/modules/7.2.8/updates/marble-fingerprint
for module in goodix_fp dm-snapshot; do
    link="$dir/$module.ko"
    if [ "$(readlink "$link" 2>/dev/null)" = "/usr/lib/modules/7.2.8/extra/$module.ko" ]; then
        unlink "$link" || :
    fi
done
rmdir "$dir" 2>/dev/null || :
/sbin/depmod -a 7.2.8 || true
systemctl enable marble-hal-mounts.service marble-fp-hal.service marble-fingerprint-ready.path || :
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
%preun
if [ "$1" -eq 0 ]; then
    if [ -d /run/systemd/system ]; then
        systemctl stop marble-fingerprint-ready.path marble-fp-hal.service || :
    fi
    systemctl disable marble-fingerprint-ready.path marble-fp-hal.service marble-hal-mounts.service || :
fi
%postun
if [ -x /sbin/depmod ]; then /sbin/depmod -a 7.2.8 || :; fi
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
%posttrans
# When switching from jolla-devicelock-{daemon,plugin}-encsfa to
# sailfish-devicelock-fpd in a single transaction, the outgoing %preun/%postun
# removes the encpartition symlink and nemo-devicelock.service alias. Restore
# both cleanly once the transaction completes.
if [ -x /usr/lib64/qt5/plugins/devicelock/encsfa-fpd ]; then
    if [ ! -L /usr/lib64/qt5/plugins/devicelock/encpartition ] || \
       [ "$(readlink /usr/lib64/qt5/plugins/devicelock/encpartition 2>/dev/null)" != "encsfa-fpd" ]; then
        ln -sfn encsfa-fpd /usr/lib64/qt5/plugins/devicelock/encpartition || :
    fi
    systemctl enable sailfish-devicelock-encsfa-fpd.service || :
    if [ -d /run/systemd/system ]; then
        systemctl daemon-reload || :
    fi
fi


%files
%defattr(-,root,root,-)
%attr(0644,root,root) /lib/modules/7.2.8/extra/dm-bufio.ko
%attr(0644,root,root) /lib/modules/7.2.8/extra/dm-snapshot.ko
%attr(0644,root,root) /lib/modules/7.2.8/extra/dm-verity.ko
%attr(0644,root,root) /lib/modules/7.2.8/extra/goodix_fp.ko
%dir %attr(0755,root,root) /usr/lib/.build-id
%dir %attr(0755,root,root) /usr/lib/.build-id/06
%attr(0777,root,root) /usr/lib/.build-id/06/c884d5221933b4757bfe943e105fa87c7fe0b0
%dir %attr(0755,root,root) /usr/lib/.build-id/13
%attr(0777,root,root) /usr/lib/.build-id/13/3609ad328db9bf3e0bf51dec523b9d17702fa8
%dir %attr(0755,root,root) /usr/lib/.build-id/2f
%attr(0777,root,root) /usr/lib/.build-id/2f/02c9570ff26b6810bc3d81f17fe2ae8e154374
%dir %attr(0755,root,root) /usr/lib/.build-id/3a
%attr(0777,root,root) /usr/lib/.build-id/3a/15db25f4924c8c759c2a5221e5fc55db2421aa
%dir %attr(0755,root,root) /usr/lib/.build-id/3e
%attr(0777,root,root) /usr/lib/.build-id/3e/1d2c92264e70a102c849dc340a3922a7590b45
%dir %attr(0755,root,root) /usr/lib/.build-id/5e
%attr(0777,root,root) /usr/lib/.build-id/5e/73961e3902200c8178db410d8ece451e852cfe
%dir %attr(0755,root,root) /usr/lib/.build-id/5f
%attr(0777,root,root) /usr/lib/.build-id/5f/b214a2dcdcf01418b34ddfe2d79b95ab29ef64
%dir %attr(0755,root,root) /usr/lib/.build-id/9f
%attr(0777,root,root) /usr/lib/.build-id/9f/bcfc852a77b91330e1e5ca193c30f1486f35a4
%dir %attr(0755,root,root) /usr/lib/.build-id/b2
%attr(0777,root,root) /usr/lib/.build-id/b2/ce84a62ff212240f6dbcdb7ef72b92bfef227e
%dir %attr(0755,root,root) /usr/lib/.build-id/c5
%attr(0777,root,root) /usr/lib/.build-id/c5/1d6fcaaac0e7950a98145fbe70ab3041b46852
%dir %attr(0755,root,root) /usr/lib/.build-id/e8
%attr(0777,root,root) /usr/lib/.build-id/e8/9df9de939803a1f214a30faecda547c8116e6d
%attr(0644,root,root) /usr/lib/modules-load.d/96-marble-fingerprint.conf
%attr(0644,root,root) /usr/lib/systemd/system/marble-fingerprint-ready.path
%attr(0644,root,root) /usr/lib/systemd/system/marble-fingerprint-ssd.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-fp-hal.service
%attr(0644,root,root) /usr/lib/systemd/system/marble-hal-mounts.service
%attr(0644,root,root) /usr/lib/systemd/system/sailfish-fpd.service.d/80-marble-fingerprint.conf
%attr(0644,root,root) /usr/libexec/marble-fingerprint/FW-SHA256SUMS
%attr(0644,root,root) /usr/libexec/marble-fingerprint/GK-PROBE-SHA256SUMS
%attr(0644,root,root) /usr/libexec/marble-fingerprint/OTA-SHA256SUMS
%attr(0755,root,root) /usr/libexec/marble-fingerprint/fp-runtime
%attr(0755,root,root) /usr/libexec/marble-fingerprint/gatekeeper
%attr(0755,root,root) /usr/libexec/marble-fingerprint/gatekeeper-status
%attr(0644,root,root) /usr/libexec/marble-fingerprint/gbinder.conf
%attr(0644,root,root) /usr/libexec/marble-fingerprint/hal.properties
%attr(0755,root,root) /usr/libexec/marble-fingerprint/hwmanager
%attr(0755,root,root) /usr/libexec/marble-fingerprint/keymint-init
%attr(0644,root,root) /usr/libexec/marble-fingerprint/ld.config.txt
%attr(0755,root,root) /usr/libexec/marble-fingerprint/listener-audit
%attr(0755,root,root) /usr/libexec/marble-fingerprint/property-service
%attr(0755,root,root) /usr/libexec/marble-fingerprint/qsee-gfmar
%attr(0755,root,root) /usr/libexec/marble-fingerprint/qsee-version
%attr(0755,root,root) /usr/libexec/marble-fingerprint/run-hal
%attr(0755,root,root) /usr/libexec/marble-fingerprint/servicemanager
%attr(0755,root,root) /usr/libexec/marble-fingerprint/ssd-view
%attr(0755,root,root) /usr/libexec/marble-fingerprint/start-trial
%attr(0755,root,root) /usr/libexec/marble-fingerprint/startup-log
%attr(0755,root,root) /usr/libexec/marble-fingerprint/stop-trial
%attr(0755,root,root) /usr/libexec/marble-fingerprint/test-r56-fingerprint.sh
%attr(0755,root,root) /usr/libexec/marble-hal/hal-helper
%attr(0755,root,root) /usr/libexec/marble-hal/marble-hal-mounts
%attr(0755,root,root) /usr/libexec/marble-hal/seed-sensors
%dir %attr(0755,root,root) /usr/share/licenses/marble-fingerprint
%attr(0644,root,root) /usr/share/licenses/marble-fingerprint/libgbinder.txt
%attr(0644,root,root) /usr/share/licenses/marble-fingerprint/libglibutil.txt
