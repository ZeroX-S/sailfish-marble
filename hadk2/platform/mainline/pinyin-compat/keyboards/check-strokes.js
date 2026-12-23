// SPDX-License-Identifier: MIT
// Execute the exact JS that was read back from the candidate RPM. No QML
// callbacks or GUI rendering in this host-only completeness check.
"use strict"
const {readFileSync} = require("node:fs")
const vm = require("node:vm")
const assert = require("node:assert/strict")
const folder = process.argv[2]
const load = f => readFileSync(folder + "/" + f, "utf8")
const table = load("handlers/MarbleStrokeData.js").replace(/^\.pragma library$/m, "")
const lookup = load("handlers/MarbleStroke.js").replace(/^\.(?:import |pragma ).*$/gm, "")
const ctx = vm.createContext({Data:{}})
vm.runInContext(table + "\nData.records=records; Data.longest=longest",ctx)
vm.runInContext(lookup,ctx)
const expected = new Map()
const chars = new Set()
const pairs = load("license/stroke-gb2312.tsv").trim().split("\n")
const signs = "一丨丿丶乛"
const code = s => Array.from(s,c => signs["hspnz".indexOf(c)]).join("")
for (const pair of pairs) {
    const [ch,raw] = pair.split("\t")
    const k = code(raw)
    assert.equal(ch.length, 1)
    assert.match(raw,/^[hspnz]{1,30}$/)
    chars.add(ch)
    if (!expected.has(k)) expected.set(k,[])
    const list = expected.get(k)
    assert(!list.includes(ch))
    list.push(ch)
}
assert.equal(expected.size,10640)
assert.equal(chars.size,6763)
assert.equal(pairs.length,11048)
let largest=0
for (const [k,exact] of expected) {
    const choices = Array.from(ctx.lookup(k))
    assert.deepEqual(choices.slice(0,exact.length),exact)
    assert.equal(choices.length,new Set(choices).size)
    assert(choices.length<=48)
    largest=Math.max(largest,exact.length)
}
const inputs=["?","一?","丨?一丨","丨乛一丨","?乛一?", "???","丿丨丿乛?丿丶","乛丿一乛?一","?".repeat(30)]
for (const key of inputs) {
    const ref = new Set()
    for (const pair of pairs) {
        const [ch,raw] = pair.split("\t")
        const strokes = code(raw)
        if (strokes.length>=key.length && Array.from(key).every((v,i)=>v==="?" || v===strokes[i])) ref.add(ch)
        if (ref.size===48) break
    }
    assert.deepEqual(Array.from(ctx.lookup(key)), Array.from(ref))
}
for (const invalid of ["","x","?*","[1]","丿7","？","一".repeat(31)]) assert.equal(ctx.lookup(invalid).length,0)
console.log(JSON.stringify({characters:chars.size,pairs:pairs.length,distinct:expected.size,max_exact:largest,reference_cases:inputs.length,invalid:7}))
