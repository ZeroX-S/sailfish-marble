// SPDX-License-Identifier: MIT
.pragma library
.import "MarbleStrokeData.js" as Data

var glyphs = "一丨丿丶乛?"

function isStroke(text) {
    return text.length === 1 && glyphs.indexOf(text) >= 0
}

// Records are sorted by stroke count, then by GB2312 level and character.
// A matching complete code always precedes a longer suggestion. A wildcard
// consumes exactly one stroke. Only our fixed numeric alphabet goes into RegExp.
function lookup(reading) {
    if (!reading.length || reading.length > Data.longest) return []
    var pattern = " "
    for (var i = 0; i < reading.length; ++i) {
        var digit = glyphs.indexOf(reading.charAt(i))
        if (digit < 0) return []
        pattern += digit === 5 ? "[1-5]" : String(digit + 1)
    }
    var matcher = new RegExp(pattern + "[1-5]*([^1-5 ])", "g")
    var results = []
    var match
    while (results.length < 48 && (match = matcher.exec(Data.records)) !== null) {
        if (results.indexOf(match[1]) < 0) results.push(match[1])
    }
    return results
}
