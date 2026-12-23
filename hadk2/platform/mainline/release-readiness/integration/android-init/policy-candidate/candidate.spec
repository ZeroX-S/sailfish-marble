%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: adaptation-marble-init-policy-candidate
Version: 0.1
Release: 1.hadk2.1
Summary: Private Android init policy candidate for Marble Halium
License: GPL-2.0-only
ExclusiveArch: aarch64
AutoReqProv: no
%description
Private, scriptless, unsigned staging payload for a Marble Halium Android
init policy candidate. It removes the donor bootctl request, disables the
unsupported IPACM autostart and disables duplicate Android hardware service
declarations. It never overwrites Android or Sailfish system paths.
%install
base=%{buildroot}/usr/share/marble-init-policy-candidate
mkdir -p "$base"
cp -R %{_sourcedir}/payload/. "$base/"
find "$base" -type d -exec chmod 755 {} +
find "$base" -type f -exec chmod 644 {} +
%files
%defattr(-,root,root,-)
/usr/share/marble-init-policy-candidate
