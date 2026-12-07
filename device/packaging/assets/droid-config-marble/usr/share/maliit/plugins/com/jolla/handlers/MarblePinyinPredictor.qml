// SPDX-License-Identifier: MIT
import com.jolla.keypad 1.0

KeypadPredictor {
    language: "zh-CN"
    property string reading
    readonly property var letterGroups: ["abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz"]

    function appendLetter(letter) {
        if (!ready || !/^[a-z]$/.test(letter) || reading.length >= 32)
            return false

        // The stock TT9 dictionary indexes Pinyin by telephone-key sequence.
        for (var i = 0; i < letterGroups.length; ++i) {
            if (letterGroups[i].indexOf(letter) >= 0) {
                appendDigit(String(i + 2), "")
                reading += letter
                return true
            }
        }
        return false
    }

    function backspace() {
        removeDigit("")
        reading = reading.slice(0, -1)
    }

    function reset() {
        clear()
        reading = ""
    }
}
