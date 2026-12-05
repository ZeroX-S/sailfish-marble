Name: marble-mesa-egl-compat
Version: 1.0
Release: 1.marble1
Summary: Virtual EGL/GLESv2 RPM Provides mapping libhybris-libEGL/libGLESv2 to Mesa Zink on marble
License: MIT
BuildArch: noarch
Requires: libEGL.so.1()(64bit)
Requires: libGLESv2.so.2()(64bit)
Provides: libhybris-libEGL = 0.0.5.54
Provides: libhybris-libGLESv2 = 0.0.5.54

%description
Virtual dependency bridge for Sailfish OS applications whose RPM spec hardcodes
Requires: libhybris-libEGL or libhybris-libGLESv2 even though they only link standard
libEGL.so.1 and libGLESv2.so.2 provided by Mesa Zink on marble. Ships zero files.

%files
