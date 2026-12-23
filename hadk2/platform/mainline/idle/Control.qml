import QtQuick 2.0
import org.nemomobile.systemsettings 1.0
QtObject {
    property DeviceInfo deviceInfo: DeviceInfo {}
    // Expression taken from display.qml after checking the packaged file.
    readonly property bool showControl: deviceInfo.hasFeature(DeviceInfo.FeatureLightSensor)
                                        && deviceInfo.hasFeature(DeviceInfo.FeatureDisplayBacklight)
    property Timer timer: Timer {
        interval: 550
        running: true
        onTriggered: {
            console.warn("light=" + deviceInfo.hasFeature(DeviceInfo.FeatureLightSensor)
                        + "|backlight=" + deviceInfo.hasFeature(DeviceInfo.FeatureDisplayBacklight)
                        + "|visible=" + showControl)
            Qt.quit()
        }
    }
}
