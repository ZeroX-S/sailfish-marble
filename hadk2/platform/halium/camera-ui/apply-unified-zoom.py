#!/usr/bin/env python3
"""Apply the audited Marble UI changes to an unmodified Jolla Camera payload."""
import argparse
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('payload',type=Path);a=p.parse_args()
base=a.payload/'usr/lib64/qt5/qml/com/jolla/camera'
def patch(path,old,new):
 f=base/path;s=f.read_text();assert s.count(old)==1,(path,old[:60],s.count(old));f.write_text(s.replace(old,new))
controller=Path(__file__).with_name('unified-zoom-controller.qml.inc').read_text()
patch(Path('capture/CaptureView.qml'),'    property bool _unload\n',controller+'\n    property bool _unload\n')
patch(Path('capture/CaptureView.qml'),'    onDeviceIdChanged: {\n','    onDeviceIdChanged: {\n        _marbleDeviceChanged()\n')
patch(Path('capture/CaptureView.qml'),'    function _zoomBy(steps) {\n','''    function _zoomBy(steps) {
        if (marbleUnifiedRearZoom) {
            marbleSetZoom(marbleLogicalZoom * Math.pow(1.15, steps), "key")
            if (captureOverlay) captureOverlay.showZoom()
            return
        }
''')
patch(Path('capture/CaptureView.qml'),'    readonly property bool _canCapture: {\n','''    readonly property bool _canCapture: {
        if (marbleUnifiedRearZoom && _marbleNeedsApply) return false
''')
patch(Path('capture/CaptureOverlay.qml'),'    function showZoom() {\n        zoomIndicator.maximumZoom = camera.maximumDigitalZoom\n','''    marbleUnifiedRearZoom: captureView.marbleUnifiedRearZoom
    marbleLogicalZoom: captureView.marbleLogicalZoom

    function showZoom() {
        zoomIndicator.maximumZoom = captureView.marbleUnifiedRearZoom
                                   ? captureView.marbleMaximumZoom : camera.maximumDigitalZoom
''')
patch(Path('capture/CaptureOverlay.qml'),'''    onPinchStarted: {
        // We're not getting notifications when the maximumDigitalZoom changes,
        // so update the value here.
        zoomIndicator.maximumZoom = camera.maximumDigitalZoom
    }

    onPinchUpdated: {
        camera.digitalZoom = Math.max(1, Math.min(
                    camera.digitalZoom + ((camera.maximumDigitalZoom - 1)
                                          * ((pinch.scale / Math.abs(pinch.previousScale) - 1))),
                    camera.maximumDigitalZoom))
        zoomIndicator.show()
    }
''','''    onPinchStarted: {
        _pinchActive = true
        captureView.marbleBeginPinch()
        zoomIndicator.maximumZoom = captureView.marbleUnifiedRearZoom
                                   ? captureView.marbleMaximumZoom : camera.maximumDigitalZoom
    }

    onPinchUpdated: {
        if (captureView.marbleUnifiedRearZoom) {
            captureView.marblePinchZoom(pinch.scale)
        } else {
            camera.digitalZoom = Math.max(1, Math.min(
                        camera.digitalZoom + ((camera.maximumDigitalZoom - 1)
                                              * ((pinch.scale / Math.abs(pinch.previousScale) - 1))),
                        camera.maximumDigitalZoom))
        }
        zoomIndicator.show()
    }

    onPinchFinished: {
        _pinchActive = false
        if (captureView.marbleUnifiedRearZoom)
            captureView._marbleLogZoom("pinch-finished", "touch")
    }
''')
patch(Path('capture/CaptureOverlay.qml'),'''        zoom: camera.digitalZoom
        maximumZoom: camera.maximumDigitalZoom
''','''        zoom: captureView.marbleUnifiedRearZoom ? captureView.marbleLogicalZoom : camera.digitalZoom
        minimumZoom: captureView.marbleUnifiedRearZoom ? captureView.marbleMinimumZoom : 1.0
        maximumZoom: captureView.marbleUnifiedRearZoom ? captureView.marbleMaximumZoom : camera.maximumDigitalZoom
        showValue: captureView.marbleUnifiedRearZoom
''')
patch(Path('settings/SettingsOverlay.qml'),'    property bool deviceToggleEnabled\n','''    property bool deviceToggleEnabled
    property bool marbleUnifiedRearZoom: false
    property real marbleLogicalZoom: 1.0
''')
patch(Path('settings/SettingsOverlay.qml'),'    CameraDeviceToggle {\n','''    CameraDeviceToggle {
        unifiedZoom: overlay.marbleUnifiedRearZoom
        zoomFactor: overlay.marbleLogicalZoom
''')
patch(Path('settings/CameraDeviceToggle.qml'),'    property string currentDeviceId\n','''    property string currentDeviceId
    property bool unifiedZoom: false
    property real zoomFactor: 1.0
''')
patch(Path('settings/CameraDeviceToggle.qml'),'    columns: orientation === Qt.Vertical ? 1 : repeater.count\n    rows: orientation === Qt.Vertical ? repeater.count : 1\n','''    columns: unifiedZoom || orientation === Qt.Vertical ? 1 : repeater.count
    rows: unifiedZoom || orientation !== Qt.Vertical ? 1 : repeater.count
''')
patch(Path('settings/CameraDeviceToggle.qml'),"            visible: cameraLabel.text != ''\n","            visible: !root.unifiedZoom && cameraLabel.text != ''\n")
patch(Path('settings/CameraDeviceToggle.qml'),'    Repeater {\n','''    SilicaItem {
        visible: root.unifiedZoom
        width: Theme.itemSizeExtraSmall
        height: Theme.itemSizeExtraSmall
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "transparent"
            border.width: Theme._lineWidth
            border.color: root.highlightColor
        }
        Label {
            anchors.centerIn: parent
            text: root.zoomFactor.toFixed(1) + "×"
            color: root.highlightColor
            font.pixelSize: Theme.fontSizeExtraSmall
            font.bold: true
        }
    }

    Repeater {
''')
patch(Path('capture/ZoomIndicator.qml'),'    property real zoom\n','''    property real zoom
    property real minimumZoom: 1.0
    property bool showValue: false
''')
patch(Path('capture/ZoomIndicator.qml'),'        text: qsTrId("jolla-camera-la-zoom")\n','        text: indicator.showValue ? indicator.zoom.toFixed(1) + "×" : qsTrId("jolla-camera-la-zoom")\n')
patch(Path('capture/ZoomIndicator.qml'),'''            horizontalCenterOffset: indicator.maximumZoom > 1
                        ? line.width * (indicator.zoom - 1) / (indicator.maximumZoom - 1)
''','''            horizontalCenterOffset: indicator.maximumZoom > indicator.minimumZoom
                        ? line.width * Math.max(0, Math.min(1, (indicator.zoom - indicator.minimumZoom)
                                                               / (indicator.maximumZoom - indicator.minimumZoom)))
''')
patch(Path('capture/ZoomIndicator.qml'),'        text: qsTrId("jolla-camera-la-zoom_min")\n','        text: indicator.showValue ? indicator.minimumZoom.toFixed(1) + "×" : qsTrId("jolla-camera-la-zoom_min")\n')
patch(Path('capture/ZoomIndicator.qml'),'        text: qsTrId("jolla-camera-la-zoom_max")\n','        text: indicator.showValue ? indicator.maximumZoom.toFixed(1) + "×" : qsTrId("jolla-camera-la-zoom_max")\n')
print('marble_camera_ui_patch=ready|changed_qml=5')
