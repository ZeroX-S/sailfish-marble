import QtQuick 2.6
import QtQml 2.2
import Sailfish.Silica 1.0
import com.jolla.settings.system 1.0
import org.nemomobile.systemsettings 1.0

ApplicationWindow {
    id: window
    visible: false
    cover: null
    width: 540
    height: 960

    MemSizeInfo { id: memSizeInfo }
    PartitionModel { id: systemPartitions; storageTypes: PartitionModel.System }
    PartitionModel { id: userPartitions; storageTypes: PartitionModel.User }
    PartitionModel { id: massPartitions; storageTypes: PartitionModel.Mass }

    Instantiator {
        id: systemRows
        model: systemPartitions
        delegate: QtObject {
            readonly property real available: model.status === PartitionModel.Mounted ? model.bytesAvailable : 0
        }
    }

    Instantiator {
        id: userRows
        model: userPartitions
        delegate: QtObject {
            readonly property real available: model.status === PartitionModel.Mounted ? model.bytesAvailable : 0
        }
    }

    Loader {
        id: about
        width: parent.width
        source: "file:///usr/share/jolla-settings/pages/about/components/MemInfoItem.qml"
    }

    Loader {
        id: storage
        anchors.fill: parent
        source: "file:///usr/share/jolla-settings/pages/storage/storage.qml"
    }

    function sumKiB(rows) {
        var sum = 0
        for (var i = 0; i < rows.count; ++i)
            sum += rows.objectAt(i).available / 1024
        return sum
    }

    function hasAvailableLabel(item, value) {
        if (item.topLabelText === value &&
                item.bottomLabelText === qsTrId("settings_storage-la-available"))
            return true

        var children = item.children || []
        for (var i = 0; i < children.length; ++i) {
            if (hasAvailableLabel(children[i], value))
                return true
        }
        return false
    }

    Timer {
        interval: 200
        running: true
        repeat: true
        property int attempts: 0

        onTriggered: {
            var systemFree = window.sumKiB(systemRows)
            var userFree = window.sumKiB(userRows)
            var totalFree = systemFree + userFree
            var ready = about.status === Loader.Ready && storage.status === Loader.Ready
            var kiBToGB = function(kib) { return kib / 1000 / 1000 / 1000 * 1024 }
            var totalGB = kiBToGB(memSizeInfo.flashSize).toFixed(0)
            var freeGB = kiBToGB(totalFree).toFixed(1)
            var template = qsTrId("settings_about-la-gb_total_and_free")
            var expected = template.arg(totalGB).arg(freeGB)
            var aboutDisplay = ready ? about.item.children[1].value : ""
            var availableLabel = Format.formatFileSize(userFree * 1024)
            var storageMatches = ready && userFree > 0 &&
                    window.hasAvailableLabel(storage.item, availableLabel)

            // Wait for the statvfs worker and the stock page delegates.
            var matched = ready && memSizeInfo.flashSize > 0 && totalFree > 0 && Number(freeGB) > 0 &&
                    about.item.systemFree === systemFree && about.item.userFree === userFree &&
                    template.indexOf("%1") >= 0 && template.indexOf("%2") >= 0 &&
                    aboutDisplay === expected && storageMatches
            if (!matched && ++attempts < 40)
                return

            console.log("mainStorageDevice=" + memSizeInfo.mainStorageDevice
                        + " flashSize=" + memSizeInfo.flashSize)
            console.log("partition_model=" + systemPartitions.count + "," + userPartitions.count
                        + "," + massPartitions.count + "," + systemFree + "," + userFree)
            console.log("about_storage_display=" + aboutDisplay)
            if (storageMatches)
                console.log("settings_storage_available=" + availableLabel)
            if (matched)
                console.log("stock_storage_qml=pass")
            Qt.quit()
        }
    }
}
