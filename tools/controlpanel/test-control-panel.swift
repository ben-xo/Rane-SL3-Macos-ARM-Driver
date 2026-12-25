// test-control-panel.swift — the SL 3's part of controlpaneltest: its stand-in box, and its own checks (its power supply
// row on each firmware, its own read of the phono sensitivities, a deck's output source). The checks every box shares,
// and the stand-in driver, are in test-panel-core.swift, which test-control-panel.sh builds with this and the app's own
// source.

import CoreAudio

/// The SL 3 behind the stand-in driver: its control bytes, which the app reads (HID 0x32) for the phono sensitivities and
/// writes (0x33) for a deck's output source; and its power supply, which firmware 2.50 reports by itself and 2.31 doesn't,
/// so the driver's status keeps what it read as the box connected.
enum BoxStandin {
    static var power = false
    static var stored = false               // the driver's copy of the box's power input, in its status
    static var storedKnown = true           // the driver has read it on this connection (0 in its status until then)
    static var panelUnanswered = false      // the box answers the driver but not the app's own 0x32
    static var asked = 0                    // reads of its control bytes it was sent
    static var source: [UInt8] = [0, 0, 0]  // each deck's output: 1 = USB audio, 0 = thru

    /// Firmware 2.50 reports its supply by itself; 2.31 doesn't. (The core's firmware is the newest until a check sets it.)
    static var reportsSupply: Bool { Standin.firmware == (0, 0) || Standin.firmware >= (2, 50) }

    /// The box's part of the driver's status: each deck's output, its power supply as the driver last read it (once the
    /// box answers, the driver's settle check has read it), and its serial number.
    static func status(_ p: inout RaneStatusPacket) {
        if Standin.answers { storedKnown = true }
        p.thru = (1 - source[0], 1 - source[1], 1 - source[2], 0)
        p.ext_power = storedKnown ? (stored ? 2 : 1) : 0
        withUnsafeMutableBytes(of: &p.serial) { $0.copyBytes(from: Array("SL3.01.00".utf8)) }
    }
    /// A command from the app, and its reply: all zero where the box doesn't answer, as the driver gives then. The app
    /// may read the control bytes and switch a deck's output, nothing else: this box's other commands can write to it.
    static func command(_ c: [UInt8]) -> [UInt8]? {
        if c[0] == 0x33, c[6] == 1, [8, 14, 20].contains(c[5]), c[7] <= 1 {
            if Standin.answers { source[Int(c[5] - 8) / 6] = c[7] }
            return Standin.answers ? Array(c[0..<5]) + [UInt8](repeating: 0, count: 59) : [UInt8](repeating: 0, count: 64)
        }
        guard c[0] == 0x32 else { fatalError("sent the box command \(c[0])") }
        asked += 1
        var r = [UInt8](repeating: 0, count: 64)
        if Standin.answers && !panelUnanswered {
            r.replaceSubrange(0..<5, with: c[0..<5])
            for deck in 0..<3 { r[5 + 3 + 6 * deck] = 5 }
            r[5 + 21] = power ? 1 : 0
        }
        return r
    }
    /// Another of the driver's properties: the SL 3's has none the app reads beyond the shared ones.
    static func property(_ s: AudioObjectPropertySelector) -> [UInt8]? { nil }
    /// ... nor any the app writes.
    static func set(_ s: AudioObjectPropertySelector, _ value: UnsafeRawPointer) -> OSStatus? { nil }
    /// The driver has the box's output volume.
    static let volume = true
    /// Back on USB, with the supply in or out: the driver reads the box's state as it connects.
    static func plug(power on: Bool) { power = on; stored = on; storedKnown = Standin.answers; Standin.plugged() }
    /// The supply plugged in or out: on 2.50 the driver's copy follows; on 2.31 it doesn't.
    static func supply(_ on: Bool) { power = on; if reportsSupply { stored = on } }
    /// Firmware older than the newest: 2.31, which boxes in the field run.
    static let oldFirmware = (major: 2, minor: 31)
    /// A change in the status, for the window to be told of.
    static func change() { supply(!power) }
}

enum BoxTest {
    /// The CPU 100 meter ticks may take: the SL 3's 12 meters take about 15 ms on an Apple silicon Mac.
    static let cpuLimitMs = 40.0
    /// The facts' thru line, as driver-facts.m prints it: each deck's output-source control byte.
    static var thruFact: String { "thru control bytes" + thisBox.decks.indices.map { " \(SL3Controls.source($0))" }.joined() }

    /// What the firmware row says: out of date (red, with the update) or the latest.
    @MainActor static func outdated(_ m: PanelModel) -> String {
        guard case .connected(let box) = m.state else { return "no box" }
        return box.firmwareOutdated ? "out of date" : "latest"
    }

    @MainActor static func checks(_ check: Check) {
        let wait = ControlPanelTest.wait, row = ControlPanelTest.row
        // The power supply row is the driver's status, which the app reads twice a second. Firmware 2.50 reports the
        // supply, so the status follows it; 2.31 doesn't, so the row keeps what the driver read as the box connected, and
        // the firmware row says to update. The app asks the box only for its phono sensitivities, once a connection.
        for (firmware, name) in [((major: 2, minor: 50), "2.50"), (BoxStandin.oldFirmware, "2.31")] {
            Standin.firmware = firmware
            for on in [true, false] {
                BoxStandin.plug(power: on)
                let m = PanelModel(); wait(0.3)
                check("\(name): opened with the supply \(on ? "in" : "out")", row(m), on ? "Yes" : "No")
            }
            // (The box connected with the supply out, as the loop above left it.)
            let known = BoxStandin.reportsSupply ? "Yes" : "No"   // 2.31: what the driver read as the box connected
            BoxStandin.supply(true)
            let m = PanelModel(); m.visible = { true }; wait(0.3); check("\(name): plugged in since the box connected, then opened", row(m), known)
            check("\(name): the firmware shown as out of date", outdated(m), BoxStandin.reportsSupply ? "latest" : "out of date")
            BoxStandin.supply(false); wait(0.8); check("\(name): plugged out while open", row(m), "No")
            BoxStandin.supply(true); wait(0.8); check("\(name): plugged in again", row(m), known)
            BoxStandin.asked = 0; wait(5); check("\(name): the box asked again", "\(BoxStandin.asked)", "0")
            Standin.unplug(); wait(0.8); check("\(name): the box unplugged", row(m), "no box")
            BoxStandin.plug(power: false); wait(0.8); check("\(name): back, with the supply out", row(m), "No")
            Standin.answers = false; Standin.unplug(); wait(0.8); BoxStandin.plug(power: true); wait(0.8); check("\(name): back, the box not answering", row(m), "—")
            Standin.answers = true; wait(2.8); check("\(name): then answering", row(m), "Yes")
        }
        // The app's own read unanswered: the box has settled once the driver says it's connected, so the panel says it
        // didn't answer, and doesn't ask it again on a timer; the power row is the driver's status all along.
        Standin.firmware = thisBox.latestFirmware; Standin.answers = true; BoxStandin.plug(power: true); BoxStandin.panelUnanswered = true
        do {
            let m = PanelModel(); m.visible = { true }; wait(0.3)
            check("the app's own read unanswered, the driver's status says", row(m), "Yes")
            check("  the notice", m.notice ?? "no notice", "The \(thisBox.name) didn't answer when its settings were read. Unplug it and plug it in again.")
            BoxStandin.asked = 0; wait(5); check("  times the box is asked again in 5 s", "\(BoxStandin.asked)", "0")
        }
        BoxStandin.panelUnanswered = false
        // A deck switched: nothing said, and its output-source control byte written.
        BoxStandin.plug(power: false)
        let m = PanelModel(); wait(0.3)
        m.setThru(deck: 1, on: false); wait(0.3); check("a deck switched: what it says", m.notice ?? "nothing", "nothing")
        check("and it switched", "\(BoxStandin.source)", "[0, 1, 0]")
    }
}
