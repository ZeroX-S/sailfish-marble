#!/bin/sh
set -eu
base=/var/lib/marble-hadk
cd "$base/build-p10-camera-capture"
root=$PWD/root
a=$base/android-source
b=$a/prebuilts/runtime/mainline/runtime/sdk/android/arm64/lib
cc -O2 -Wall -Wextra -Werror -fPIE -pie -nostdlib -fno-builtin -fno-stack-protector \
    -fno-omit-frame-pointer -mno-outline-atomics -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 \
    -D_Nonnull= -D_Nullable= '-D__INTRODUCED_IN(x)=' '-D__DEPRECATED_IN(x)=' \
    -I"$a/hardware/libhardware/include_all" -I"$a/system/core/libsystem/include" \
    -I"$a/system/core/libcutils/include" -I"$a/system/media/camera/include" \
    -I"$a/frameworks/native/libs/nativewindow/include" -I"$a/frameworks/native/libs/arect/include" \
    "$b/crtbegin_dynamic.o" probe-camera-frame.c -L"$b" -lc -ldl "$b/crtend_android.o" \
    -Wl,--dynamic-linker,/system/bin/bootstrap/linker64 -o camera-frame-probe
# GCC runs on the ARM64 guest. Both headers and link targets come from the release.
cc --sysroot="$root" -O2 -Wall -Wextra -Werror -shared -fPIC \
    -I"$root/usr/include/gstreamer-1.0" -I"$root/usr/include/glib-2.0" \
    -I"$root/usr/lib64/glib-2.0/include" -L"$root/usr/lib64" \
    -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$root/usr/lib64:$root/lib64" \
    -I"$base/build-droidmedia-v1/exact-droidmedia/usr/include/droidmedia" \
    marblecamsrc.c -lgstbasecamerabinsrc-1.0 -lgstphotography-1.0 -lgstvideo-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0 -ldl -o libgstmarblecamera.so
cc --sysroot="$root" -B"$root/usr/lib64/" -O2 -Wall -Wextra -Werror \
    -I"$root/usr/include/glib-2.0" -I"$root/usr/lib64/glib-2.0/include" \
    -L"$root/usr/lib64" -Wl,-rpath-link,"$root/usr/lib64:$root/lib64" \
    check-camera-grant.c -lgio-2.0 -lgobject-2.0 -lglib-2.0 -o check-camera-grant
cc --sysroot="$root" -B"$root/usr/lib64/" -O2 -Wall -Wextra -Werror \
    -Wl,-z,relro,-z,now dispatch-camera.c -o dispatch-camera

qt=$root/usr/include/qt5
moc=$base/sfos-5322/rootfs/usr/lib64/qt5/bin/moc
"$moc" -I"$qt/QtMultimedia/5.6.2/QtMultimedia" marblevideobackend.h -o moc_marblevideobackend.cpp
c++ --sysroot="$root" -O2 -Wall -Wextra -Werror -std=c++11 -shared -fPIC -fvisibility=hidden \
    -DQT_NO_KEYWORDS -DQT_NO_DEBUG \
    -isystem "$qt" -isystem "$qt/QtCore" -isystem "$qt/QtGui" \
    -isystem "$qt/QtQml" -isystem "$qt/QtQuick" -isystem "$qt/QtMultimedia" \
    -isystem "$qt/QtCore/5.6.3/QtCore" -isystem "$qt/QtGui/5.6.3/QtGui" \
    -isystem "$qt/QtMultimedia/5.6.2/QtMultimedia" \
    -isystem "$root/usr/include/gstreamer-1.0" -isystem "$root/usr/include/glib-2.0" \
    -isystem "$root/usr/lib64/glib-2.0/include" -L"$root/usr/lib64" \
    -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath-link,"$root/usr/lib64:$root/lib64:$root/marble-gpu/lib" \
    marblevideobackend.cpp moc_marblevideobackend.cpp -lQt5MultimediaQuick_p -l:libQt5Quick.so.5 \
    -lQt5Multimedia -lqgsttools_p -lQt5Gui -lQt5Core -l:libGLESv2.so.2 \
    -lgstvideo-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0 \
    -o libgstmarblevideobackend.so
