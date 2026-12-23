Name: adaptation-marble-gst-iris
Version: 1.28.6
Release: 2
Summary: Opt-in H.264 decoder for the Marble V4L2 Iris codec
License: LGPL-2.1-or-later
Requires: gstreamer1.0-plugins-good = 1.28.6+git1-1.15.4.jolla
Requires: adaptation-marble-iris-firmware-path = 0.1-1
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%description
Process-specific plugin path for the Marble Iris V4L2 H.264 decoder.
Re-open the decoder on seek, prefer linear NV12 for CPU clients and keep
explicit DMA-BUF requests. The stock plugin is left in place.
%install
install -Dm755 %{_sourcedir}/libgstvideo4linux2.so %{buildroot}/usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
%files
%defattr(-,root,root,-)
%dir /usr/lib64/marble-iris
%dir /usr/lib64/marble-iris/gstreamer-1.0
/usr/lib64/marble-iris/gstreamer-1.0/libgstvideo4linux2.so
