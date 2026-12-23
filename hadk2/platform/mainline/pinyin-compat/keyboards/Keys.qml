// SPDX-License-Identifier: MIT
import QtQuick 2.6
import com.jolla.keyboard 1.0

Item {
    id: fixture
    width: 1080
    height: 900
    property bool passed: false
    property alias editor: input
    property alias keyboard: board
    property alias canvas: backing
    property alias geometry: metrics
    property var model: null
    property var pasteInputHandler: null
    readonly property string base: "file:///usr/share/maliit/plugins/com/jolla/"
    readonly property string stroke: "zh_cn_stroke_simplified.qml"
    readonly property string pinyin: "zh_cn_pinyin.qml"
    readonly property string alternative: "marble_zh_cn_pinyin.qml"
    readonly property string numbers: "NumberLayoutPortrait.qml"
    readonly property string latin: "en.qml"
    property var handlers: ({})
    property var current: null
    LayoutModel { id: layouts; filter: LayoutModel.ShowAll }
    InputHandlerManager { id: manager }
    TextInput { id: field; width: 860; height: 100; echoMode: input.hiddenText ? TextInput.Password : TextInput.Normal }
    TextInput { id: otherField; width: 860; height: 100 }
    QtObject {
        id: input
        signal focusTargetChanged()
        property var destination: field
        property bool hiddenText: false
        property bool predictionEnabled: true
        property bool active: true
        property bool surroundingTextValid: false
        property int appOrientation: 0
        property int cursorPosition: field.cursorPosition
        property int contentType: 0
        property var actionKeyOverride: ({icon:"", label:"", enabled: true, highlighted:false})
        property var extensions: ({})
        property string preedit
        property int commits
        property int actions
        function sendPreedit(s) { preedit = s }
        function sendCommit(s) { commits++; preedit = ""; destination.insert(destination.cursorPosition, s) }
        function sendKey(k) {
            require(k === Qt.Key_Backspace, "unexpected key")
            if (field.cursorPosition > 0) field.remove(field.cursorPosition - 1, field.cursorPosition)
        }
        function activateActionKey() { ++actions }
        function clean() { preedit = ""; field.text = ""; commits = 0; actions = 0 }
    }
    QtObject {
        id: board
        property Item layout
        property Item pasteInputHandler
        property bool inSymView
        property bool inSymView2
        property color popperBackgroundColor: "#202020"
        property bool expandedPaste: false
        property int height: 620
        property bool pasteEnabled: false
        property bool chineseOverrideForEnter: false
        property bool isShiftLocked: false
        property bool isShifted: false
        property bool moving: false
        property bool hasHorizontalPadding: false
        property bool splitEnabled: false
        property bool portraitMode: true
        property bool layoutChangeAllowed: true
        property int characterKeyCounter
        property int shiftResets
        function resetShift() { ++shiftResets }
        function toggleSymbolMode() { inSymView = !inSymView; inSymView2 = false }
    }
    QtObject {
        id: backing
        property int activeIndex: -1
        property var layoutModel: ({inputHandlers:handlers, inputHandlersInitialized:true, enabledCount:4})
    }
    QtObject {
        id: metrics
        property int keyHeightPortrait: 124
        property int keyHeightLandscape: 92
        property int functionKeyWidthPortrait: 115
        property int punctuationKeyPortait: 110
        property int shiftKeyWidthPortrait: 120
        property int shiftKeyWidthPortraitNarrow: 110
        property int symbolKeyWidthPortraitNarrow: 100
        property int cornerPadding: 12
        property int popperRadius: 12
        property int clearPasteMargin: 12
        property int keyRadius: 12
    }
    function require(ok, msg) { if (!ok) throw Error(msg) }
    function component(url) {
        var c = Qt.createComponent(url)
        require(c.status === Component.Ready, "component " + url + " " + c.errorString())
        return c
    }
    function setup() {
        var c = component("file:///usr/lib64/qt5/qml/com/jolla/keyboard/InputHandler.qml")
        board.pasteInputHandler = pasteInputHandler = manager.createInstance(c, fixture)
        require(pasteInputHandler, "plain handler")
        for (var i = 0; i < 2; ++i) {
            var key = i === 0 ? "Xt9CpInputHandler.qml" : "MarblePinyinInputHandler.qml"
            c = component(base + "handlers/" + key)
            handlers[key] = manager.createInstance(c, fixture)
            require(handlers[key], "handler " + key)
        }
    }
    function show(name) {
        var n = name === numbers ? -1 : layouts.getLayoutIndex(name)
        require(n >= 0 || name === numbers, "missing layout " + name)
        var src = n < 0 ? null : layouts.get(n)
        var expected = (name === numbers || name === latin) ? "" :
                       name === alternative ? "MarblePinyinInputHandler.qml" : "Xt9CpInputHandler.qml"
        require(!src || (src.handler || "") === expected, "layout mapping " + name)
        var target = expected ? handlers[expected] : pasteInputHandler
        model = {type:src ? src.type : "", languageCode:"CN", handler:expected, index:-1}
        var c = component(base + (name === numbers ? "" : "layouts/") + name)
        var page = c.createObject(fixture, {portraitMode:true, layoutIndex:-1, useTopItem:false})
        require(page, "page load " + name + " " + c.errorString())
        require((page.handler || pasteInputHandler) === target, "wrong handler " + name)
        var previous = board.layout
        board.layout = page
        current = target
        if (previous) previous.destroy()
        symbols(false, false)
        console.log("layout=" + name + "|type=" + page.type + "|handler=" + (expected || "plain"))
    }
    function symbols(s, second) {
        board.inSymView = s
        board.inSymView2 = second
        board.layout.attributes.inSymView = s
        board.layout.attributes.inSymView2 = second
    }
    function find(item, key) {
        if (!item.visible || !item.enabled) return null
        if (typeof item.keyType === "number" && typeof item.text === "string" &&
                (typeof key === "string" ? item.text === key : item.key === key)) return item
        for (var i=0; i<item.children.length; ++i) {
            var found = find(item.children[i], key)
            if (found) return found
        }
        return null
    }
    function press(k) {
        var key = find(board.layout, k)
        require(key && key.width > 0 && key.height > 0, "missing real key " + k)
        current._handleKeyPress(key)
        current._handleKeyClick(key)
        key.clicked()
        current._handleKeyRelease()
    }
    function switchSymbols(s) {
        var button = findSymbol(board.layout)
        require(button && board.inSymView !== s, "symbol toggle")
        button.clicked()
        require(board.inSymView === s, "symbol callback")
        board.layout.attributes.inSymView = board.inSymView
        board.layout.attributes.inSymView2 = board.inSymView2
    }
    function findSymbol(page) {
        if (!page.visible || !page.enabled) return null
        if (page.keyType === KeyType.SymbolKey) return page
        for (var i=0; i<page.children.length; ++i) {
            var key = findSymbol(page.children[i])
            if (key) return key
        }
        return null
    }
    function typeText(s) { for (var i=0; i<s.length; ++i) press(s.charAt(i)) }
    function clean() {
        current._reset()
        input.clean()
    }
    function pending(s, candidate) {
        require(input.preedit === s && current.reading === s, "preedit mismatch, expected '" + s + "', got '" + input.preedit + "' and '" + current.reading + "'")
        require(current.candidates.indexOf(candidate) >= 0, "missing " + candidate + ", found " + current.candidates.slice(0,8))
    }
    function empty(handler) {
        require(handler.reading === "" && !handler.candidates.length && !input.preedit, "composition retained")
    }
    function select(text) {
        var idx = current.candidates.indexOf(text)
        var prev = field.text
        var count = input.commits
        require(idx >= 0, "no candidate " + text)
        current.select(text, idx)
        require(field.text === prev + text && input.commits === count+1, "unexpected commit " + text)
        empty(current)
        current.select(text, idx)
        require(input.commits === count+1, "duplicate selection")
    }
    // Drive the actual prediction delegate and its model role to the handler.
    function clickCandidate(label, vertical) {
        var expected = current.candidates.indexOf(label)
        require(expected >= 0, "choice missing")
        var bar = (vertical ? current.verticalItem : current.topItem).createObject(fixture,{width:1080,height:vertical ? 900 : 132})
        require(bar, "suggestion view")
        var view = null
        for (var i=0; i<bar.children.length; ++i)
            if (bar.children[i].handler === current) view = bar.children[i]
        require(view && view.model && view.count === current.candidates.length, "view count")
        view.currentIndex = expected
        view.forceLayout()
        var delegate = view.currentItem
        var matched = false
        require(delegate && delegate.width>0 && delegate.height>0 && delegate.enabled, "no delegate")
        for (var j=0; j<delegate.children.length; ++j)
            if (delegate.children[j].text === label && delegate.children[j].visible) matched = true
        require(matched, "delegate text mismatch")
        var count = input.commits
        var before = field.text
        delegate.clicked(null)
        require(field.text === before+label && input.commits === count+1, "delegate failed")
        empty(current)
        require(view.count === 0, "stale visible candidates")
        console.log("delegate=" + (vertical?"vertical":"horizontal") + "|choice=" + expected + "|text=matched|commits=1|model=empty")
        bar.destroy()
    }
    function legacy() {
        show(stroke)
        typeText("丨乛一丨")
        require(field.text === "丨乛一丨" && input.commits === 4 && !input.preedit.length && !current.candidates.length, "old stroke control")
        console.log("control=literal|commits=4|candidates=0|preedit=0")
        clean()
        show(pinyin)
        typeText("nihao")
        pending("nihao","你好")
        select("你好")
        console.log("control=pinyin|candidate=nihao|commits=1")
    }
    function predictive(name) {
        show(name)
        clean()
        typeText("nihao")
        pending("nihao","你好")
        press(Qt.Key_Backspace)
        require(input.preedit === "niha" && !input.commits, "Pinyin delete")
        press("o")
        clickCandidate("你好",name === alternative)
        console.log("pinyin=" + name + "|backspace=niha|candidate=nihao|commit=1|reset=clear")
    }
    function fields(name, reading, choice, plain) {
        show(name)
        for (var i=0; i<2; ++i) {
            clean()
            typeText(reading)
            pending(reading,choice)
            var index = current.candidates.indexOf(choice)
            input.clean()
            if (i===0) input.hiddenText = true
            else input.predictionEnabled = false
            empty(current)
            require(!input.hiddenText || field.echoMode === TextInput.Password, "echo mode")
            current.select(choice,index)
            require(!field.text.length && !input.commits && !input.preedit, "late selection")
            press(plain)
            require(field.text === plain && input.commits === 1, "plain key")
            empty(current)
            if (input.hiddenText)
                require(field.displayText !== field.text, "unmasked")
            input.hiddenText = false
            input.predictionEnabled = true
            empty(current)
            current.select(choice,index)
            require(input.commits === 1, "late selection on reentry")
            clean()
            typeText(reading)
            select(choice)
        }
        clean()
        typeText(reading)
        var staleIndex = current.candidates.indexOf(choice)
        input.clean()
        input.active = false
        empty(current)
        input.active = true
        current.select(choice,staleIndex)
        require(staleIndex >= 0 && !input.commits, "loss of focus")
        empty(current)
        typeText(reading)
        pending(reading,choice)
        var lastChoice = current.candidates.indexOf(choice)
        input.clean()
        input.destination = otherField
        input.focusTargetChanged()
        current.select(choice,lastChoice)
        require(!input.commits && !field.text.length && !otherField.text.length, "ordinary transfer accepted a stale candidate")
        typeText(reading)
        current.select(choice,current.candidates.indexOf(choice))
        require(input.commits === 1 && otherField.text === choice && !field.text.length, "second editor did not accept a fresh selection")
        otherField.text = ""
        input.destination = field
        input.focusTargetChanged()
        empty(current)
        console.log("fields=" + name + "|hidden=masked|prediction_off=clear|blur=clear|move=clear|stale=ignored|reentry=2")
    }
    function strokeTest() {
        show(stroke)
        clean()
        typeText("丨乛一丨")
        pending("丨乛一丨","中")
        require(input.commits === 0 && current.candidates[0] === "中", "exact result")
        press(Qt.Key_Backspace)
        pending("丨乛一","口")
        press("丨")
        current.select("中",1)
        require(!input.commits, "selection at wrong index")
        clickCandidate("中",false)
        typeText("丨乛一一丨一丶一")
        clickCandidate("国",true)
        require(field.text === "中国" && input.commits === 2, "not composed")
        press(Qt.Key_Backspace)
        require(field.text === "中", "plain backspace")
        console.log("stroke=china|typed=12|commits=2|backspace=preedit-and-editor|wrong_index=ignored")
        clean()
        typeText("丿丨丿乛丨丿丶")
        select("你")
        typeText("乛丿一乛丨一")
        select("好")
        require(field.text === "你好", "variant")
        clean()
        typeText("丨?一丨")
        pending("丨?一丨","中")
        select("中")
        typeText("一丨丿丶")
        press(Qt.Key_Return)
        require(field.text === "中木" && input.actions === 0, "enter")
        empty(current)
        typeText("丨乛一丨")
        press(Qt.Key_Space)
        require(field.text === "中木中" && input.commits === 3, "space")
        empty(current)
        console.log("stroke=variants|nihao=2|wildcard=1|enter=1|space=1")
        clean()
        for (var j=0; j<31; ++j) press("一")
        require(current.reading.length === 30 && !current.candidates.length, "limit")
        press(Qt.Key_Return)
        require(!input.commits && !input.actions && !field.text.length, "invalid code leaked")
        for (var k=0; k<30; ++k) press(Qt.Key_Backspace)
        empty(current)
        console.log("stroke=limit|accepted=30|overlong=ignored|raw=0|deleted=30")
    }
    function change() {
        show(pinyin)
        clean()
        typeText("nihao")
        pending("nihao","你好")
        var old = current
        show(stroke)
        require(current === old, "shared handler not shared")
        empty(old)
        typeText("丨乛一丨")
        pending("丨乛一丨","中")
        show(pinyin)
        empty(old)
        typeText("nihao")
        show(latin)
        empty(old)
        typeText("hello")
        require(field.text === "hello" && input.commits === 5, "english")
        show(numbers)
        typeText("1234567890")
        require(field.text === "hello1234567890" && input.commits === 15, "number keys")
        show(stroke)
        switchSymbols(true)
        typeText("123#%")
        symbols(true, true)
        typeText("@/?")
        switchSymbols(false)
        require(field.text === "hello1234567890123#%@/?" && input.commits === 23, "symbols entered composition")
        empty(current)
        typeText("丨乛一丨")
        select("中")
        show(alternative)
        typeText("nihao")
        select("你好")
        require(field.text === "hello1234567890123#%@/?中你好", "restored")
        console.log("switch=pass|ascii=5|numbers=10|symbols=8|wildcard_in_symbols=literal|reentry=2|commits=25")
    }
    function check() {
        if (typeof handlers["Xt9CpInputHandler.qml"].strokeMode === "undefined") {
            legacy()
            return
        }
        predictive(pinyin)
        predictive(alternative)
        strokeTest()
        change()
        fields(stroke,"丨乛一丨","中","丨")
        fields(pinyin,"nihao","你好","a")
        fields(alternative,"nihao","你好","a")
    }
    function run() {
        try { setup(); check(); passed = true }
        catch(err) { console.error("failure=" + err + " at " + err.stack) }
        Qt.quit()
    }
}
