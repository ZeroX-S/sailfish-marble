%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: adaptation-marble-service-watch
Summary: Use pidfds and a persistent system bus connection for Marble service supervision
Version: 0.1
Release: 1
License: GPL-2.0-only AND MIT
ExclusiveArch: aarch64
AutoReqProv: no
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: adaptation-marble-halium-gnss = 0.1-56.10.1
Requires: adaptation-marble-halium-camera = 0.1-56.5.1
Requires: adaptation-marble-halium-vibrator = 0.1-56
Requires: adaptation-marble-halium-modem = 0.1-56
Requires: systemd-libs = 238+git27-1.17.1.jolla
Requires: /bin/sh
Requires: /usr/bin/sha256sum
Requires: libc.so.6(GLIBC_2.34)(64bit)
Requires: libsystemd.so.0()(64bit)
%description
Keep distribution start, readiness and shutdown logic. After readiness
watch the existing services and processes without repeatedly spawning
systemctl, cat and sleep. No service actions are part of this package.
%install
install -d -m755 %{buildroot}/usr/libexec/marble-supervise
INSTALL_LIST
%files
%defattr(-,root,root,-)
%dir /usr/libexec/marble-supervise
FILE_LIST
