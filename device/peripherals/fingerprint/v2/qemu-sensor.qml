import QtQml 2.2
import org.nemomobile.devicelock 1.0

QtObject {
    property FingerprintSensor sensor: FingerprintSensor {}
    property Timer settle: Timer {
        interval: 3000
        running: true
        onTriggered: {
            console.log("SETTINGS_HAS_SENSOR=" + sensor.hasSensor)
            Qt.quit()
        }
    }
}
