Name: adaptation-marble-kgsl-ready
Version: 0.1
Release: 1
Summary: Wait briefly for Marble GPU binding before the first verified KGSL probe
License: GPL-2.0-only
BuildArch: aarch64
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: adaptation-marble-startup-readiness = 0.1-2
Requires: systemd
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Delay the first KGSL device open while Adreno is binding. The original device
identity checks, hardware probe, failure propagation and cleanup remain active.
No service is started, stopped or restarted on installation or removal.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%post
systemctl daemon-reload || :
%postun
systemctl daemon-reload || :
%files
%defattr(-,root,root,-)
/usr/libexec/marble-kgsl-ready
/etc/systemd/system/marble-halium-hwc2-prepare.service.d/zz-marble-kgsl-ready.conf
