// SPDX-License-Identifier: MIT
// Use the same installed backends, power condition and unpaired filter as Settings.
// No visible window, access to device names, pairing, connection, or sound calls.
import QtQuick 2.0
import org.kde.bluezqt 1.0 as BluezQt
import Connman 0.2

QtObject {
    id: root
    readonly property string scenario: "inspect"
    property NetworkTechnology btTech: NetworkTechnology { path: Connman.bluetoothTechnologyPath }
    readonly property QtObject manager: BluezQt.Manager
    readonly property QtObject adapter: manager ? manager.usableAdapter : null
    readonly property bool powered: btTech.available && btTech.powered && !!adapter && adapter.powered
    readonly property bool discovering: !!adapter && adapter.discovering
    property Item counter: Item {
        Repeater {
            id: nearby
            model: BluezQt.DevicesModel { filters: BluezQt.DevicesModelPrivate.UnpairedDevices }
            delegate: Item {}
        }
        Repeater {
            id: saved
            model: BluezQt.DevicesModel { filters: BluezQt.DevicesModelPrivate.PairedDevices }
            delegate: Item {}
        }
    }
    property int tick: 0
    property int phase: 0
    property int since: 0
    property int peak: 0
    function report(stage) {
        console.warn("bt_test=" + stage + "|tick=" + tick + "|available=" + Number(btTech.available)
                     + "|connman=" + Number(btTech.powered) + "|adapter=" + Number(!!adapter)
                     + "|powered=" + Number(powered) + "|discovering=" + Number(discovering)
                     + "|nearby=" + nearby.count + "|paired=" + saved.count)
    }
    function move(state, stage) {
        phase = state
        since = tick
        report(stage)
    }
    function finish(stage) {
        report(stage)
        timer.stop()
        Qt.quit()
    }
    property Timer timer: Timer {
        interval: 200
        running: true
        repeat: true
        onTriggered: {
            tick++
            var elapsed = tick - since
            if (phase === 0) {
                if (tick < 7) return
                if (!manager || !btTech.available || btTech.powered || powered || discovering
                        || nearby.count !== 0 || saved.count !== 0) {
                    finish("refused")
                    return
                }
                if (scenario === "inspect") { finish("idle"); return }
                if (scenario !== "discovery" && scenario !== "release") {
                    finish("unknown"); return
                }
                move(1, "enable")
                btTech.powered = true
            } else if (phase === 1) {
                if (elapsed > 28 || saved.count > 0 || discovering) { finish("conflict"); return }
                if (powered && !adapter.pairable && !adapter.discoverable && elapsed >= 6) {
                    move(2, "start")
                    adapter.startDiscovery()
                }
            } else if (phase === 2) {
                if (elapsed > 23 || !powered) { finish("no_discovery"); return }
                if (discovering) move(3, "scanning")
            } else if (phase === 3) {
                if (!powered || !discovering || saved.count > 0 || adapter.pairable || adapter.discoverable) {
                    finish("interrupted"); return
                }
                peak = Math.max(peak, nearby.count)
                if (elapsed % 5 === 0) report("sample")
                if (elapsed >= 30) {
                    if (scenario === "release") { finish("leaving"); return }
                    move(4, "stop")
                    adapter.stopDiscovery()
                }
            } else if (phase === 4) {
                if (elapsed > 20 || !powered) { finish("not_stopped"); return }
                if (!discovering && elapsed >= 5) {
                    if (saved.count > 0 || btTech.connected || adapter.discoverable) {
                        finish("in_use"); return
                    }
                    move(5, "disable")
                    btTech.powered = false
                }
            } else if (phase === 5) {
                if (elapsed > 25) { finish("not_restored"); return }
                if (!btTech.powered && !powered && !discovering && elapsed >= 5) {
                    finish(peak > 0 ? "complete" : "no_device")
                }
            }
        }
    }
}
