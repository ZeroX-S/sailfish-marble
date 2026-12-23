    // Marble's main and ultrawide cameras share one logical focal-length scale.
    // The camera backend performs the crop for preview, stills and video.
    readonly property bool _marbleRearPair: {
        var devices = camera.backFacingCameras || []
        var main = false, wide = false
        for (var i = 0; i < devices.length; ++i) {
            main = main || devices[i].deviceId === "0"
            wide = wide || devices[i].deviceId === "2"
        }
        return main && wide
    }
    readonly property bool marbleUnifiedRearZoom: _marbleRearPair
                                                  && (deviceId === "0" || deviceId === "2")
    readonly property real marbleMinimumZoom: recording || startingRecording
                                              ? _marbleBaseZoom(deviceId) : 0.6
    readonly property real marbleMaximumZoom: (recording || startingRecording) && deviceId === "2"
                                              ? 2.4 : 4.0
    property real marbleLogicalZoom: 1.0
    property real _marbleSavedRearZoom: 1.0
    property real _marblePinchStartZoom: 1.0
    property string _marbleLastDevice: ""
    property string _marblePendingDevice: ""
    property bool _marbleNeedsApply: false
    property int _marbleApplyAttempts: 0

    function _marbleBaseZoom(id) {
        return id === "2" ? 0.6 : 1.0
    }

    function _marbleLogZoom(event, reason) {
        console.log("marble_unified_zoom=" + event + "|reason=" + reason
                    + "|logical=" + marbleLogicalZoom.toFixed(3)
                    + "|device=" + camera.deviceId
                    + "|digital=" + camera.digitalZoom.toFixed(3)
                    + "|maximum=" + camera.maximumDigitalZoom
                    + "|recording=" + recording)
    }

    function _marbleDeviceChanged() {
        var previous = _marbleLastDevice
        var next = String(Settings.deviceId)
        _marbleLastDevice = next
        // A computed binding can still contain the preceding device's value
        // inside deviceIdChanged. Classify the explicit new ID here.
        console.log("marble_unified_zoom=device-change|from=" + previous + "|to=" + next
                    + "|saved=" + _marbleSavedRearZoom.toFixed(3))
        if (!_marbleRearPair || (next !== "0" && next !== "2")) {
            _marbleNeedsApply = false
            _marblePendingDevice = ""
            return
        }
        if (_marblePendingDevice !== next) {
            marbleLogicalZoom = previous === Settings.global.frontFacingDeviceId
                                ? _marbleSavedRearZoom : _marbleBaseZoom(next)
        }
        _marbleNeedsApply = true
        _marbleApplyAttempts = 0
    }

    function marbleBeginPinch() {
        _marblePinchStartZoom = marbleLogicalZoom
        if (marbleUnifiedRearZoom)
            _marbleLogZoom("pinch-start", "touch")
    }

    function marblePinchZoom(scale) {
        marbleSetZoom(_marblePinchStartZoom * scale, "pinch")
    }

    function marbleSetZoom(value, reason) {
        if (!marbleUnifiedRearZoom || !isFinite(value) || value <= 0)
            return
        marbleLogicalZoom = Math.max(marbleMinimumZoom, Math.min(marbleMaximumZoom, value))
        _marbleSavedRearZoom = marbleLogicalZoom
        _marbleNeedsApply = true
        _marbleApplyAttempts = 0
        _marbleApplyZoom(reason)
    }

    function _marbleApplyZoom(reason) {
        if (!marbleUnifiedRearZoom || !_marbleNeedsApply || !effectiveActive)
            return
        if (++_marbleApplyAttempts > 80) {
            _marbleNeedsApply = false
            _marblePendingDevice = ""
            marbleLogicalZoom = _marbleBaseZoom(deviceId) * camera.digitalZoom
            _marbleLogZoom("failed", "camera-not-ready")
            return
        }
        // Hysteresis avoids repeated device reloads when fingers hover at 1x.
        // During recording only the current sensor's crop can be changed.
        var target = deviceId
        if (!recording && !startingRecording && !captureBusy) {
            if (deviceId === "0" && marbleLogicalZoom < 0.98)
                target = "2"
            else if (deviceId === "2" && marbleLogicalZoom >= 1.02)
                target = "0"
        }
        // Let an in-flight reload finish before following a reversed gesture.
        if (_cameraChanging || camera.cameraStatus !== Camera.ActiveStatus)
            return
        if (target !== deviceId) {
            console.log("marble_unified_zoom=switch|reason=" + reason
                        + "|from=" + deviceId + "|to=" + target
                        + "|logical=" + marbleLogicalZoom.toFixed(3))
            _marblePendingDevice = target
            Settings.deviceId = target
            return
        }
        var maximum = camera.maximumDigitalZoom
        if (maximum <= 1)
            return // Qt discovers this after camera activation, without a notify.
        var digital = Math.max(1, Math.min(maximum, marbleLogicalZoom / _marbleBaseZoom(deviceId)))
        camera.digitalZoom = digital
        _marbleNeedsApply = false
        _marblePendingDevice = ""
        _marbleLogZoom("applied", reason)
    }

    on_MarbleRearPairChanged: {
        if (_marbleRearPair) {
            _marbleDeviceChanged()
            console.log("marble_unified_zoom=ready|range=0.6-4.0|main=0|ultrawide=2")
        }
    }

    Timer {
        id: marbleZoomSettle
        interval: 100
        repeat: true
        running: captureView._marbleNeedsApply && captureView.effectiveActive
                 && captureView.marbleUnifiedRearZoom
        onTriggered: captureView._marbleApplyZoom("settle")
    }

    Timer {
        interval: 700
        running: camera.cameraStatus === Camera.ActiveStatus && captureView.effectiveActive
        onTriggered: {
            console.log("marble_focus_capabilities=observed|device=" + camera.deviceId
                        + "|supported=" + CameraConfigs.supportedFocusModes
                        + "|mode=" + camera.focus.focusMode
                        + "|touch=" + captureView.touchFocusSupported)
            if (captureView.marbleUnifiedRearZoom) {
                captureView._marbleNeedsApply = true
                captureView._marbleApplyAttempts = 0
                captureView._marbleApplyZoom("activated")
            }
        }
    }
