// SPDX-License-Identifier: MIT
import QtQuick 2.0
import "MarbleStroke.js" as Stroke
import Sailfish.Silica.private 1.0 as SilicaPrivate
import com.jolla.keyboard 1.0
import com.meego.maliitquick 1.0

InputHandler {
    id: pinyinHandler

    readonly property bool compositionAllowed: MInputMethodQuick.active !== false
                                               && !MInputMethodQuick.hiddenText
                                               && MInputMethodQuick.predictionEnabled
    readonly property var activePage: keyboard.layout || null
    readonly property bool strokeMode: !!activePage && activePage.type === "china_stroke"
    property string strokes
    readonly property string reading: !compositionAllowed ? "" :
                                      strokeMode ? strokes : dictionary.reading

    // The stock layouts share a single handler instance. A layout switch
    // must not transfer the pending composition into the other layout.
    onActivePageChanged: {
        if (dictionary && (strokes.length || dictionary.reading.length)) {
            reset()
            if (MInputMethodQuick.active && !MInputMethodQuick.hiddenText
                    && MInputMethodQuick.predictionEnabled)
                MInputMethodQuick.sendPreedit("", Maliit.PreeditDefault)
        }
    }
    onActiveChanged: if (!active && dictionary) reset()
    onCompositionAllowedChanged: if (!compositionAllowed && dictionary) reset()
    // An ordinary editor can replace another without changing input hints.
    // The old composition is local. Do not send anything to the new editor.
    Connections {
        target: MInputMethodQuick
        onFocusTargetChanged: pinyinHandler.reset()
    }
    readonly property var candidates: suggestions.strings

    MarblePinyinPredictor {
        id: dictionary
    }

    SilicaPrivate.StringListModel {
        id: suggestions
        propertyName: "text"
        strings: !pinyinHandler.reading.length ? [] :
                 pinyinHandler.strokeMode ? Stroke.lookup(pinyinHandler.strokes) : dictionary.candidates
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
                id: verticalList
                handler: pinyinHandler
                model: suggestions
            }
        }
    }

    function reset() {
        strokes = ""
        dictionary.reset()
    }

    function commit(text) {
        if (!compositionAllowed || !reading.length) {
            reset()
            return
        }
        MInputMethodQuick.sendCommit(text)
        reset()
    }

    onSelect: {
        if (compositionAllowed && reading.length && index >= 0 && index < candidates.length && candidates[index] === text)
            commit(text)
    }

    function handleKeyClick() {
        if (!compositionAllowed) {
            if (strokes.length || dictionary.reading.length)
                reset()
            return false
        }

        var key = pressedKey.key
        var text = pressedKey.text
        if (key === Qt.Key_Backspace && reading.length) {
            if (strokeMode) strokes = strokes.slice(0, -1)
            else dictionary.backspace()
            MInputMethodQuick.sendPreedit(reading, Maliit.PreeditDefault)
            return true
        }
        if (strokeMode && !keyboard.inSymView && Stroke.isStroke(text)) {
            if (strokes.length < 30) {
                strokes += text
                MInputMethodQuick.sendPreedit(strokes, Maliit.PreeditDefault)
            }
            return true
        }
        if (!strokeMode && dictionary.appendLetter(text.toLowerCase())) {
            MInputMethodQuick.sendPreedit(reading, Maliit.PreeditDefault)
            keyboard.resetShift()
            return true
        }
        if (!reading.length)
            return false
        if (key === Qt.Key_Shift || (!text.length && key !== Qt.Key_Return))
            return false

        if (strokeMode && !candidates.length) {
            // A sequence with no match can be edited. Never leak raw codes.
            if (key === Qt.Key_Space || key === Qt.Key_Return) return true
            reset()
            MInputMethodQuick.sendPreedit("", Maliit.PreeditDefault)
            return false
        }
        var first = candidates.length ? candidates[0] : reading
        commit(first)
        return key === Qt.Key_Space || key === Qt.Key_Return
    }
}
