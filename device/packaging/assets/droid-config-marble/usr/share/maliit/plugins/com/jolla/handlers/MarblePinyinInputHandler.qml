// SPDX-License-Identifier: MIT
import QtQuick 2.0
import Sailfish.Silica.private 1.0 as SilicaPrivate
import com.jolla.keyboard 1.0
import com.meego.maliitquick 1.0

InputHandler {
    id: pinyinHandler

    readonly property string reading: dictionary.reading
    readonly property var candidates: suggestions.strings

    MarblePinyinPredictor {
        id: dictionary
    }

    SilicaPrivate.StringListModel {
        id: suggestions
        propertyName: "text"
        strings: pinyinHandler.reading.length ? dictionary.candidates : []
    }

    topItem: Component {
        TopItem {
            HorizontalPredictionListView {
                handler: pinyinHandler
                model: suggestions
            }
        }
    }

    verticalItem: Component {
        Item {
            VerticalPredictionListView {
                handler: pinyinHandler
                model: suggestions
            }
        }
    }

    function reset() {
        dictionary.reset()
    }

    function commit(text) {
        MInputMethodQuick.sendCommit(text)
        reset()
    }

    onSelect: commit(text)

    function handleKeyClick() {
        if (MInputMethodQuick.hiddenText || !MInputMethodQuick.predictionEnabled)
            return false

        var key = pressedKey.key
        var text = pressedKey.text
        if (key === Qt.Key_Backspace && reading.length) {
            dictionary.backspace()
            MInputMethodQuick.sendPreedit(reading, Maliit.PreeditDefault)
            return true
        }
        if (dictionary.appendLetter(text.toLowerCase())) {
            MInputMethodQuick.sendPreedit(reading, Maliit.PreeditDefault)
            keyboard.resetShift()
            return true
        }
        if (!reading.length)
            return false
        if (key === Qt.Key_Shift || (!text.length && key !== Qt.Key_Return))
            return false

        var first = candidates.length ? candidates[0] : reading
        commit(first)
        return key === Qt.Key_Space || key === Qt.Key_Return
    }
}
