import QtQuick 2.0
import QtQuick.Window 2.0
import com.jolla.settings.system 1.0

Window {
    MemSizeInfo {
        id: memSizeInfo
    }

    Timer {
        interval: 1
        running: true
        onTriggered: {
            console.log("mainStorageDevice=" + memSizeInfo.mainStorageDevice
                        + " flashSize=" + memSizeInfo.flashSize)
            Qt.quit()
        }
    }
}
