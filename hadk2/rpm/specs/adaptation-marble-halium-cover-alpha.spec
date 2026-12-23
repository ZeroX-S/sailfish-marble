%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
%global _binary_payload w9.gzdio
%global _buildhost marble-hadk2
%global _rpmformat 4
Name: adaptation-marble-halium-cover-alpha
Version: 0.1
Summary: Marble transparent app covers
License: Multiple
Group: Unspecified
Release: 56.11
AutoReqProv: no
Requires: sailjail

%description
Marble transparent app covers

%install
mkdir -p "%{buildroot}"
cp -a "%{_sourcedir}/payload/." "%{buildroot}/"
%post
/usr/libexec/marble-cover-alpha/sailjail-base install
%preun
if [ "$1" -eq 0 ]; then
    /usr/libexec/marble-cover-alpha/sailjail-base remove
fi


%files
%defattr(-,root,root,-)
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id
%dir %artifact %attr(0755,root,root) /usr/lib/.build-id/a0
%artifact %attr(0777,root,root) /usr/lib/.build-id/a0/19a1fc15b47dc4a501359195776a0bbfdc8057
%attr(0644,root,root) /usr/lib/environment.d/80-marble-cover-alpha.conf
%attr(0644,root,root) /usr/lib/systemd/user.conf.d/80-marble-cover-alpha.conf
%attr(0755,root,root) /usr/lib64/qt5/plugins/generic/libmarblecoveralpha.so
%attr(0755,root,root) /usr/libexec/marble-cover-alpha/sailjail-base
