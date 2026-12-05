Name: marble-droidmedia
Version: 0.20260902.0
Release: 3.marble1
Summary: Native droidmedia codec broker for Marble
License: MIT
BuildArch: aarch64
Provides: droidmedia = %{version}
Conflicts: droidmedia
Conflicts: libhybris
Conflicts: libhybris-libhybris
Requires: systemd
Requires: ffmpeg >= 8.1.2
Source0: libdroidmedia.so
Source1: libhybris-common.so.1
Source2: codec-broker
Source3: marble-droidmedia-codec.socket
Source4: marble-droidmedia-codec@.service
Source5: gstdroidcodec.conf

%description
GLIBC droidmedia codec ABI and a native socket-activated worker using the
installed Sailfish FFmpeg libraries.

%install
install -D -m 0755 %{SOURCE0} %{buildroot}%{_libdir}/libdroidmedia.so
install -D -m 0755 %{SOURCE1} %{buildroot}%{_libdir}/libhybris-common.so.1
install -D -m 0755 %{SOURCE2} %{buildroot}%{_libexecdir}/marble-droidmedia/codec-broker
install -D -m 0644 %{SOURCE3} %{buildroot}%{_unitdir}/marble-droidmedia-codec.socket
install -D -m 0644 %{SOURCE4} %{buildroot}%{_unitdir}/marble-droidmedia-codec@.service
install -D -m 0644 %{SOURCE5} %{buildroot}%{_sysconfdir}/gst-droid/gstdroidcodec.conf

%post -p /sbin/ldconfig
%postun -p /sbin/ldconfig

%files
%{_libdir}/libdroidmedia.so
%{_libdir}/libhybris-common.so.1
%dir %{_libexecdir}/marble-droidmedia
%{_libexecdir}/marble-droidmedia/codec-broker
%{_unitdir}/marble-droidmedia-codec.socket
%{_unitdir}/marble-droidmedia-codec@.service
%dir %{_sysconfdir}/gst-droid
%config(noreplace) %{_sysconfdir}/gst-droid/gstdroidcodec.conf
