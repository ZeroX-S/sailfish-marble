Name: gstreamer1.0-droid
Version: 0.20260928.0
Release: 2.marble1
Summary: Mesa-compatible GStreamer codecs for Marble
License: LGPL-2.1-or-later
BuildArch: aarch64
Provides: gstreamer1.0-droid = %{version}
Requires: marble-droidmedia >= 0.20260902.0
Requires: droidmedia >= 0.20260902.0
Source0: libgstdroid.so
Source1: libgstdroid-1.0.so.1.0.0
Source2: COPYING

%description
GStreamer droid video and audio codec elements using the native Marble broker
and ordinary system-memory buffers. Includes the release's public support ABI.

%install
install -D -m 0755 %{SOURCE0} %{buildroot}%{_libdir}/gstreamer-1.0/libgstdroid.so
install -D -m 0755 %{SOURCE1} %{buildroot}%{_libdir}/libgstdroid-1.0.so.1.0.0
ln -s libgstdroid-1.0.so.1.0.0 %{buildroot}%{_libdir}/libgstdroid-1.0.so.0
install -D -m 644 %{SOURCE2} %{buildroot}%{_datadir}/licenses/%{name}/COPYING

%post -p /sbin/ldconfig
%postun -p /sbin/ldconfig

%files
%{_libdir}/gstreamer-1.0/libgstdroid.so
%{_libdir}/libgstdroid-1.0.so.0
%{_libdir}/libgstdroid-1.0.so.1.0.0
%license %{_datadir}/licenses/%{name}/COPYING
