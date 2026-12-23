#!/usr/bin/env python3
"""Patch only the recovered Marble handler. Do not edit the stock keyboard."""
import difflib,hashlib,sys,shutil
from pathlib import Path
old,out=map(Path,sys.argv[1:3])
rel='usr/share/maliit/plugins/com/jolla/handlers/MarblePinyinInputHandler.qml'
assert hashlib.sha256((old/rel).read_bytes()).hexdigest()=='19204c673136400348ddd9b9e43019c2049038f083fa8b23080afb17856132e8'
shutil.copytree(old,out,symlinks=True)
p=out/rel
s=p.read_text()
def edit(a,b):
    global s
    assert s.count(a)==1
    s=s.replace(a,b)
edit('    readonly property string reading: dictionary.reading','''    readonly property bool compositionAllowed: !MInputMethodQuick.hiddenText
                                               && MInputMethodQuick.predictionEnabled
    readonly property string reading: compositionAllowed ? dictionary.reading : ""

    // Clear just this handler. Never send preedit or a commit to the new field.
    onCompositionAllowedChanged: {
        if (!compositionAllowed && dictionary && dictionary.reading.length)
            reset()
    }''')
edit('    function commit(text) {\n        MInputMethodQuick.sendCommit(text)','''    function commit(text) {
        if (!compositionAllowed || !reading.length) {
            reset()
            return
        }
        MInputMethodQuick.sendCommit(text)''')
edit('    onSelect: commit(text)','''    onSelect: {
        if (compositionAllowed && reading.length && candidates.indexOf(text) >= 0)
            commit(text)
    }''')
edit('        if (MInputMethodQuick.hiddenText || !MInputMethodQuick.predictionEnabled)\n            return false','''        if (!compositionAllowed) {
            if (dictionary.reading.length)
                reset()
            return false
        }''')
p.write_text(s)
print('field_transition_handler_sha256='+hashlib.sha256(p.read_bytes()).hexdigest())
