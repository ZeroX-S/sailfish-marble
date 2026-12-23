#!/usr/bin/env python3
"""Commit native Qt focus bindings before sending the point and AF trigger."""
import argparse
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('payload', type=Path)
args = parser.parse_args()
file = args.payload / 'usr/lib64/qt5/qml/com/jolla/camera/capture/CaptureView.qml'
text = file.read_text()
before = '''    function setFocusPoint(point) {
        focusTimer.restart()
        camera.unlock()
        tapFocusActive = true
        camera.focus.customFocusPoint = point
        camera.searchAndLock()
    }
'''
after = '''    readonly property int marbleFocusPreviewCorrection: camera.position === Camera.BackFace ? 180 : 0
    property point _marblePendingFocusPoint: Qt.point(0.5, 0.5)
    property int _marbleFocusCommitAttempts: 0

    function setFocusPoint(point) {
        focusTimer.restart()
        camera.unlock()
        _marblePendingFocusPoint = point
        _marbleFocusCommitAttempts = 0
        tapFocusActive = true
        // Qt's focus mode and point-mode bindings must reach CameraBinFocus
        // before setCustomFocusPoint sends its region-of-interest event.
        marbleTouchFocusCommit.restart()
    }

    Timer {
        id: marbleTouchFocusCommit
        interval: 16
        repeat: true
        onTriggered: {
            if (!captureView.tapFocusActive || !captureView.effectiveActive) {
                stop()
                return
            }
            if (camera.cameraStatus !== Camera.ActiveStatus
                    || camera.focus.focusPointMode !== Camera.FocusPointCustom
                    || camera.focus.focusMode !== Camera.FocusAuto) {
                if (++captureView._marbleFocusCommitAttempts >= 90) {
                    stop()
                    captureView.tapFocusActive = false
                    camera.unlock()
                    console.log("marble_touch_focus=blocked|reason=native-controls-not-ready")
                }
                return
            }
            stop()
            focusTimer.restart()
            camera.focus.customFocusPoint = captureView._marblePendingFocusPoint
            console.log("marble_touch_focus=request|x=" + captureView._marblePendingFocusPoint.x
                        + "|y=" + captureView._marblePendingFocusPoint.y
                        + "|point_mode=" + camera.focus.focusPointMode
                        + "|focus_mode=" + camera.focus.focusMode)
            camera.searchAndLock()
        }
    }
'''
assert text.count(before) == 1
text = text.replace(before, after)
before = '''    function _resetFocus() {
        focusTimer.running = false
'''
assert text.count(before) == 1
text = text.replace(before, '''    function _resetFocus() {
        marbleTouchFocusCommit.stop()
        focusTimer.running = false
''')
file.write_text(text)
text = file.read_text()
before = '        rotation: -captureView.viewfinderOrientation\n'
assert text.count(before) == 1
file.write_text(text.replace(before, '        rotation: -captureView.viewfinderOrientation - captureView.marbleFocusPreviewCorrection\n'))
overlay = file.with_name('CaptureOverlay.qml')
text = overlay.read_text()
before = '            switch ((360 - captureView.viewfinderOrientation) % 360) {'
assert text.count(before) == 1
overlay.write_text(text.replace(before, '            switch ((720 - captureView.viewfinderOrientation - captureView.marbleFocusPreviewCorrection) % 360) {'))
print('marble_touch_focus_patch=ready|binding-order=deferred-commit|native-region-and-trigger=yes')
