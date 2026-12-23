#!/bin/sh
profile=/sys/firmware/devicetree/base/chosen/marble,halium-camera
if [ -s "$profile" ] && [ "$(tr -d '\000' < "$profile")" = imx355 ]; then
    printf '%s\n' QT_GSTREAMER_CAMERABIN_SRC=droidcamsrc QT_GSTREAMER_CAMERABIN_VIDEOSRC=droidcamsrc
    if [ -x /usr/share/marble-halium/camera/software-avc/set-codec-mount-readonly ]; then
        printf '%s\n' GST_DROIDCAMSRC_ANDROID_SOFTWARE_AVC=1
    fi
fi
