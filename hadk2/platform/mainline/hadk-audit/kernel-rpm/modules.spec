Name: kernel-adaptation-halium-marble-modules
Version: 7.2.8
Release: 1
Summary: Stock r56 module inventory from the verified Marble LVM2 archive
License: GPL-2.0-only
ExclusiveArch: aarch64
AutoReqProv: no
Requires: adaptation-marble-halium-official-std = 0.1-19
Requires: adaptation-marble-halium-fingerprint = 0.1-56.8
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Image-build component for the original r56 kernel ABI. Includes the 1,353
base modules outside the fingerprint package. Depmod indexes are generated
when assembling the image. This is not a boot image, module updater or
replacement for board overlays. No live scriptlets or partition writes.
%install
mkdir -p %{buildroot}
cp -a %{_sourcedir}/payload/. %{buildroot}/
%files -f %{_sourcedir}/manifest
%defattr(-,root,root,-)
