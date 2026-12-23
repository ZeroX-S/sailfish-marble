Name: adaptation-marble-dsme-temperature
Version: 0.1
Release: %{marble_rev}
Summary: Discover delayed Marble temperature sources on DSME heartbeats
License: LGPL-2.1-only
AutoProv: no
ExclusiveArch: aarch64
%global debug_package %{nil}
%global _build_id_links none
%global __os_install_post %{nil}
Requires: dsme = 0.84.9-1.13.2.jolla
Requires: libdsme = 0.67.0-1.7.4.jolla
Requires: adaptation-marble-halium-official-std = %{board_release}
%if 0%{?newabi}
Requires: kernel-uname-r(7.2.8-marble-hadk2)
%endif
%description
Retain the release-specific DSME module list. After fast retry expires,
use the existing internal heartbeat to check for a missing measurement.
This is an observer only. No service restart or thermal policy changes.

%install
install -Dm755 %{_sourcedir}/observer.so %{buildroot}/usr/lib64/dsme/marble-thermal.so
%if 0%{?newabi}
install -Dm644 %{_sourcedir}/updated.conf %{buildroot}/etc/dsme/modules.conf
install -Dm755 %{_sourcedir}/marble-iphb.so %{buildroot}/usr/lib64/dsme/marble-iphb.so
%else
install -Dm644 %{_sourcedir}/current.conf %{buildroot}/etc/dsme/modules.conf
%endif
%pre -p /bin/sh
set -eu
sha256sum -c - <<'DIST'
2ff6e626e60e620f8b52663b3f6a4e35e33752a74049f29bd111ffa08b6bd42f  /usr/lib64/dsme/startup.so
02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe  /usr/lib64/dsme/thermalmanager.so
89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /usr/sbin/dsme-server
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
DIST
cfg=/etc/dsme/modules.conf
if [ -e "$cfg" ] || [ -L "$cfg" ];then
 [ -f "$cfg" ] && [ ! -L "$cfg" ] && [ "$1" -gt 1 ] || exit 1
 [ "$(rpm -qf --qf '%%{NAME}' "$cfg")" = adaptation-marble-dsme-temperature ] ||exit 1
 hash=$(sha256sum "$cfg"|cut -d' ' -f1)
 case "$hash" in
  18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691) ;;
  ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac)
   echo '711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f  /usr/lib64/dsme/marble-iphb.so'|sha256sum -c - ;;
  *) exit 1;;
 esac
fi
%files
%defattr(-,root,root,-)
%attr(0644,root,root) /etc/dsme/modules.conf
%attr(0755,root,root) /usr/lib64/dsme/marble-thermal.so
%if 0%{?newabi}
%attr(0755,root,root) /usr/lib64/dsme/marble-iphb.so
%endif
