#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-peripherals-p1p2
cc -O2 -Wall -Wextra -Werror -fPIC -DPIC -shared -Iheaders/usr/include \
    -isystem ../android-source/hardware/qcom-caf/sm8450/audio/pal \
    sources/device/peripherals/audio/pcm-marble-pal.c -Lpal/lib -Lfixture/usr/lib64 \
    -lpal -l:libasound.so.2 -pthread -Wl,--disable-new-dtags,-rpath,/usr/lib64/marble-audioreach \
    -o libasound_module_pcm_marble_pal.so
