    // Guest-only instrumentation for the production QML Camera instance.
    readonly property var verificationCamera: viewfinder ? viewfinder.source : null

    ConfigurationValue {
        key: "/apps/jolla-camera/verification/zoom"
        defaultValue: 1
        onValueChanged: {
            if (page.verificationCamera && value >= 1) {
                page.verificationCamera.digitalZoom = value
                console.info("qemu_qt_zoom=set|id=" + page.verificationCamera.deviceId
                             + "|requested=" + value + "|current=" + page.verificationCamera.digitalZoom)
            }
        }
    }

    Connections {
        target: page.verificationCamera
        onMaximumDigitalZoomChanged: {
            console.info("qemu_qt_zoom=max|id=" + target.deviceId + "|maximum=" + target.maximumDigitalZoom
                         + "|current=" + target.digitalZoom)
        }
    }

    Connections {
        target: page.verificationCamera ? page.verificationCamera.imageCapture : null
        onImageExposed: console.info("qemu_qt_shutter=exposed|request=" + requestId
                                     + "|zoom=" + page.verificationCamera.digitalZoom)
        onImageSaved: console.info("qemu_qt_shutter=saved|request=" + requestId
                                   + "|zoom=" + page.verificationCamera.digitalZoom)
    }
