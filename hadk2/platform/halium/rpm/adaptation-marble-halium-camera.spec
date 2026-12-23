Name: adaptation-marble-halium-camera
Version: 0.1
Release: %{?marble_camera_release}%{!?marble_camera_release:2}
Summary: Marble cameras through the Android Camera3 provider
License: GPL-2.0-only AND LGPL-2.0-or-later
Source0: %{name}-%{version}.tar.gz
ExclusiveArch: aarch64
Requires: jolla-camera = 1.3.19-1.13.1.jolla
Requires: qt5-qtmultimedia-plugin-mediaservice-gstcamerabin
Requires: ohm
Requires: ohm-plugin-core
Requires: ohm-plugin-resolver
Requires: ohm-plugin-ruleengine
Requires: ohm-plugin-signaling
Requires: lxc
Conflicts: gstreamer1.0-droid

%global __strip /bin/true
%global debug_package %{nil}
%global __requires_exclude_from ^%{_datadir}/marble-halium/camera/.*$
%global __provides_exclude_from ^%{_datadir}/marble-halium/camera/.*$

%description
Connect Marble's native camera sensors to the Sailfish camera application
through Halium. The board profile uses libcamera in the Android Camera3 module,
the stock Android provider and media framework, and the Sailfish 5.3.0.26
GStreamer Droid plugin. The AVC edition records preview frames through
Android's software MediaCodec.

%prep
%setup -q

%build

%install
install -D -m 0755 start-sidecar-camera.sh %{buildroot}%{_libexecdir}/marble-halium-camera/start
install -D -m 0644 marble-halium-camera.service %{buildroot}%{_unitdir}/marble-halium-camera.service
install -D -m 0755 marble-halium-camera-environment.sh \
    %{buildroot}%{_prefix}/lib/systemd/user-environment-generators/65-marble-halium-camera
install -D -m 0644 marble-camera-resource.conf \
    %{buildroot}%{_datadir}/dbus-1/system.d/marble-halium-camera-resource.conf
install -d %{buildroot}%{_unitdir}/marble-halium-development.target.wants
ln -s ../marble-halium-camera.service %{buildroot}%{_unitdir}/marble-halium-development.target.wants/marble-halium-camera.service
install -d %{buildroot}%{_datadir}/marble-halium/camera
cp -a camera/. %{buildroot}%{_datadir}/marble-halium/camera/
install -D -m 0755 gst/usr/lib64/gstreamer-1.0/libgstdroid.so \
    %{buildroot}%{_libdir}/gstreamer-1.0/libgstdroid.so
install -m 0755 gst/usr/lib64/libgstdroid-1.0.so.1.0.0 %{buildroot}%{_libdir}/
ln -s libgstdroid-1.0.so.1.0.0 %{buildroot}%{_libdir}/libgstdroid-1.0.so.0

%post -p /sbin/ldconfig

%postun -p /sbin/ldconfig

%files
%defattr(-,root,root,-)
%license COPYING.gstreamer-droid
%{_libexecdir}/marble-halium-camera
%{_unitdir}/marble-halium-camera.service
%{_unitdir}/marble-halium-development.target.wants/marble-halium-camera.service
%{_prefix}/lib/systemd/user-environment-generators/65-marble-halium-camera
%{_datadir}/dbus-1/system.d/marble-halium-camera-resource.conf
%{_datadir}/marble-halium/camera
%{_libdir}/gstreamer-1.0/libgstdroid.so
%{_libdir}/libgstdroid-1.0.so.0
%{_libdir}/libgstdroid-1.0.so.1.0.0
