Name: adaptation-marble-gallery-iris
Version: 0.1
Release: 1
Summary: Select the Iris plugin directory only in the Sailfish Gallery
License: MIT
BuildArch: noarch
Requires: adaptation-marble-gst-iris = 1.28.6-2
Requires: jolla-gallery = 1.2.1-1.14.2.jolla
Requires: sailjail = 1.2.0-1.20.2.jolla
%global __os_install_post %{nil}
%global debug_package %{nil}
%description
Set one plugin path in the existing application profile mechanism. Leaves
media permissions, launcher, D-Bus service, audio, camera and default plugin
paths intact. Removal restores the standard lookup on next app launch.
%install
install -Dm644 %{_sourcedir}/jolla-gallery.profile %{buildroot}/etc/sailjail/permissions/jolla-gallery.profile
%pre
set -eu
p=/etc/sailjail/permissions/jolla-gallery.profile
if [ -e "$p" ] || [ -L "$p" ];then
 [ "$1" -gt 1 ] && rpm -qf "$p"|grep -q '^adaptation-marble-gallery-iris-' || exit 1
fi
%files
%defattr(-,root,root,-)
/etc/sailjail/permissions/jolla-gallery.profile
