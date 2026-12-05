#!/bin/sh
# Run from the Lima build directory after verifying and extracting the Sailfish RPMs.
set -eu
work=$(pwd -P)
src=$work/source
inc=$work/sysroot/usr/include
lib=$work/sysroot/usr/lib64
sf=$work/../build-modem-gnss-v2/qemu-root/usr/lib64
[ "$(uname -m)" = aarch64 ]
test -f "$lib/libofonobinderpluginext.so.1.1.41"
test -f "$lib/libgbinder-radio.so.1.6.7"

# pkg-config emits a list of compiler arguments.
cc -std=c11 -O2 -Wall -Wextra -Werror -fPIC -fvisibility=hidden \
    -shared -Wl,-z,defs -Wl,-z,now -Wl,-z,relro \
    -I"$inc" -I"$inc/gutil" -I"$inc/gbinder" -I"$inc/gbinder-radio" \
    -I"$inc/ofonobinderpluginext" $(pkg-config --cflags gobject-2.0) \
    -L"$lib" -L"$sf" -Wl,-rpath-link,"$lib:$sf" \
    -o binder-ext-qti.so "$src/binder-ext-qti.c" \
    -lofonobinderpluginext -lgbinder -l:libgobject-2.0.so.0 -l:libglib-2.0.so.0

cc -std=c11 -O2 -Wall -Wextra -Werror -Wl,-z,defs \
    -Wl,--dynamic-linker=/lib/ld-linux-aarch64.so.1 \
    -I"$inc/gutil" -I"$inc/gbinder" -I"$inc/gbinder-radio" $(pkg-config --cflags glib-2.0) \
    -L"$lib" -L"$sf" -Wl,-rpath-link,"$lib:$sf" \
    -o qemu-radio-mock "$src/qemu-radio-mock.c" -lgbinder -l:libglib-2.0.so.0

cc -std=c11 -O2 -Wall -Wextra -Werror -static -o enter-ims "$src/enter-ims.c"
patch -s -o radio-properties-ims.c "$src/radio-property-service.c" "$src/radio-properties-ims.patch"
cc -std=c11 -O2 -Wall -Wextra -Werror -static -o radio-properties-ims radio-properties-ims.c
cat "$src/hidl-services" "$src/hidl-ims-services" > hidl-services-ims

readelf -h binder-ext-qti.so | grep -E 'Type:.*DYN|Machine:.*AArch64'
readelf -d binder-ext-qti.so | grep NEEDED
nm -D --defined-only binder-ext-qti.so | grep ' ofono_plugin_desc$'
