Name: kernel-adaptation-halium-marble-hadk1
Version: 7.2.8
Release: 1
Summary: Private Marble arm64 kernel and its versioned modules for offline staging
License: GPL-2.0-only
ExclusiveArch: aarch64
AutoReqProv: no
Provides: kernel-uname-r(7.2.8-marble-hadk1)
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Offline board engineering candidate. The image, configuration, symbol data
and checksums are stored under a private versioned directory. All kernel
modules use a separate uname -r tree. No bootloader, partition, service
or other release is modified. No Android or board firmware is included.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files
%defattr(-,root,root,-)
/lib/modules/7.2.8-marble-hadk1
/usr/lib/modules/7.2.8-marble-hadk1
/usr/lib/marble-kernel/7.2.8-marble-hadk1
