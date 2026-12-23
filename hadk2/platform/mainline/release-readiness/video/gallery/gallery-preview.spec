Name: adaptation-marble-gallery-preview
Version: 1.0.12
Release: 1
Summary: Private Marble thumbnail cache library for process-level tests
License: BSD-3-Clause
Requires: nemo-qml-plugin-thumbnailer-qt5 = 1.0.12-1.10.3.jolla
Requires: thumbnaild = 0.1.3-1.9.2.jolla
Requires: qt5-qtgui = 5.6.3+git61-1.20.1.jolla
Requires: qt5-qtcore = 5.6.3+git61-1.20.1.jolla
Requires: mlite-qt5 = 0.5.5-1.15.4.jolla
AutoProv: no
%global __os_install_post %{nil}
%global debug_package %{nil}

%description
Limit the cache hit to valid sources for an explicitly selected thumbnaild
process. The original launcher, QML plugin, service file and public library
remain under their original package ownership. No activation is included.

%install
install -Dm755 %{_sourcedir}/libnemothumbnailer-qt5.so.1 %{buildroot}/usr/lib64/marble-gallery/libnemothumbnailer-qt5.so.1
install -Dm644 %{_sourcedir}/LICENSE.BSD %{buildroot}/usr/share/licenses/%{name}/LICENSE.BSD

%files
%defattr(-,root,root,-)
%dir /usr/lib64/marble-gallery
/usr/lib64/marble-gallery/libnemothumbnailer-qt5.so.1
%dir /usr/share/licenses/%{name}
/usr/share/licenses/%{name}/LICENSE.BSD
