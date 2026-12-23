import QtQuick 2.0
import Sailfish.Gallery 1.0
import QtDocGallery 5.0
import Sailfish.Silica 1.0
QtObject {
    property Item collection: Item {
        id: holder
        // MODELS
        Repeater {
            model: photosModel
            delegate: ThumbnailImage {
                size: 128
                contentHeight: 128
                property url mediaUrl: model.url
                source: mediaUrl
                Component.onCompleted: console.log("delegate=" + mediaUrl + "|initial=" + status + "|" + _thumbnail.sourceSize + "|mime=" + mimeType)
                onStatusChanged: console.log("thumb=" + mediaUrl + "|status=" + status + "|mime=" + mimeType)
            }
        }
        property string previous: ""
        property int tick: 0
        property int stable: 0
        function record(model) {
            var rows = []
            for (var i=0; i<model.count; ++i) {
                var o = model.get(i)
                rows.push(String(o.url).replace("file:///home/index-test/","") + ":" + o.width + "x" + o.height)
            }
            return rows.sort().join(",")
        }
        function step() {
            ++tick
            var status = [photosModel.status, screenshotsModel.status, androidStorage.status, videosModel.status].join(",")
            var current = "photos=" + record(photosModel) + "|screenshots=" + record(screenshotsModel)
                        + "|android=" + record(androidStorage) + "|videos=" + videosModel.count
            if (status.match(/^[45],[45],[45],[45]$/) && current == previous) {
                ++stable
                if (stable == 2) {
                    console.log("tick=" + tick + "|status=" + status + "|" + current)
                    if (current == "photos=|screenshots=|android=|videos=0" && tick > 12)
                        Qt.quit()
                }
            } else {
                stable = 0
            }
            previous = current
            if (tick > 155) {
                console.error("timeout|last=" + current)
                Qt.quit()
            }
        }
        Timer {
            interval: 200
            repeat: true
            running: true
            onTriggered: holder.step()
        }
    }
}
