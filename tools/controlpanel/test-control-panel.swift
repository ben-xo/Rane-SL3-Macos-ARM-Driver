// test-control-panel.swift — the SL 3's part of controlpaneltest: its stand-in box, and its own checks (its power supply
// row on each firmware, its phono sensitivities through the driver's settings property, a deck switched through the
// driver). The checks every box shares, and the stand-in driver, are in test-panel-core.swift, which
// test-control-panel.sh builds with this and the app's own source.

import CoreAudio

/// The SL 3 behind the stand-in driver: its phono sensitivities, which the driver serves and sets through its settings
/// property ('sl3c'); and its power supply, which firmware 2.50 reports by itself and 2.31 doesn't, so the driver's status
/// keeps what it read as the box connected. The app sends it no command of its own.
enum BoxStandin {
    static var power = false
    static var stored = false               // the driver's copy of the box's power input, in its status
    static var storedKnown = true           // the driver has read it on this connection (0 in its status until then)
    static var sens: [UInt8] = [5, 5, 5]    // each deck's phono sensitivity step, as the driver read it
    static var sensUnknown = false          // the driver doesn't know them: the settings property is refused
    static var takes = true                 // the box takes a sensitivity set
    static var reads = 0                    // reads of the settings property
    static var sets: [[UInt8]] = []         // what the app wrote to it

    /// Firmware 2.50 reports its supply by itself; 2.31 doesn't. (The core's firmware is the newest until a check sets it.)
    static var reportsSupply: Bool { Standin.firmware == (0, 0) || Standin.firmware >= (2, 50) }

    /// The box's part of the driver's status: each deck's output, its power supply as the driver last read it (once the
    /// box answers, the driver's settle check has read it), and its serial number.
    static func status(_ p: inout RaneStatusPacket) {
        if Standin.answers { storedKnown = true }
        p.ext_power = storedKnown ? (stored ? 2 : 1) : 0
        withUnsafeMutableBytes(of: &p.serial) { $0.copyBytes(from: Array("SL3.01.00".utf8)) }
    }
    /// A command from the app: it sends the SL 3 none (its decks and sensitivities go through the driver's properties), and
    /// this box's commands can write to it.
    static func command(_ c: [UInt8]) -> [UInt8]? { fatalError("sent the box command \(c[0])") }
    /// The driver's settings property, read: each deck's sensitivity, while the box answers and the driver knows them.
    static func property(_ s: AudioObjectPropertySelector) -> [UInt8]? {
        guard s == SL3Settings.property else { return nil }
        reads += 1
        return Standin.answers && !sensUnknown ? sens : nil
    }
    /// ... and written, [deck, step]: taken while the box takes it, and then read again, as the driver does.
    static func set(_ s: AudioObjectPropertySelector, _ value: UnsafeRawPointer) -> OSStatus? {
        guard s == SL3Settings.property else { return nil }
        let v = [UInt8](value.load(as: Unmanaged<CFData>.self).takeUnretainedValue() as Data)
        sets.append(v)
        guard Standin.answers && takes, v.count == 2, v[0] < 3, v[1] < 16 else { return kAudioHardwareUnspecifiedError }
        sens[Int(v[0])] = v[1]
        return noErr
    }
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
            BoxStandin.reads = 0; wait(5); check("\(name): the settings property read again in 5 s", "\(BoxStandin.reads)", "0")
            Standin.unplug(); wait(0.8); check("\(name): the box unplugged", row(m), "no box")
            BoxStandin.plug(power: false); wait(0.8); check("\(name): back, with the supply out", row(m), "No")
            Standin.answers = false; Standin.unplug(); wait(0.8); BoxStandin.plug(power: true); wait(0.8); check("\(name): back, the box not answering", row(m), "—")
            Standin.answers = true; wait(2.8); check("\(name): then answering", row(m), "Yes")
        }
        // The sensitivities not known to the driver: the box has settled once the driver says it's connected, so the panel
        // says it didn't answer, and doesn't read them again on a timer; the power row is the driver's status all along.
        Standin.firmware = thisBox.latestFirmware; Standin.answers = true; BoxStandin.plug(power: true); BoxStandin.sensUnknown = true
        do {
            let m = PanelModel(); m.visible = { true }; wait(0.3)
            check("the sensitivities not known to the driver, the driver's status says", row(m), "Yes")
            check("  the notice", m.notice ?? "no notice", "The \(thisBox.name) didn't answer when its settings were read. Unplug it and plug it in again.")
            BoxStandin.reads = 0; wait(5); check("  times the settings property is read again in 5 s", "\(BoxStandin.reads)", "0")
        }
        BoxStandin.sensUnknown = false
        // The sensitivities through the driver's settings property: read as the box connects; a set writes [deck, step],
        // with no command, and shows what the box has; a change the driver announces (a client's, Rane's control panel's)
        // shows at once; one the box doesn't take is said.
        do {
            BoxStandin.sens = [5, 5, 5]; BoxStandin.sets = []; BoxStandin.plug(power: false)
            let m = PanelModel(); wait(0.3)
            func shown() -> String { guard case .connected(let b) = m.state else { return "no box" }; return b.own.map { "\($0)" } ?? "none" }
            check("the sensitivities read through the settings property", shown(), "[5, 5, 5]")
            m.setSensitivity(deck: 1, step: 7)
            check("  a set: [deck, step] written, nothing said, the new value shown",
                  "\(BoxStandin.sets), \(m.notice ?? "nothing"), \(shown())", "[[1, 7]], nothing, [5, 7, 5]")
            check("  the settings property heard on the device shown",
                  "\(Standin.listenedOn[SL3Settings.property].map { "\($0)" } ?? "none")", "\(Standin.deviceID)")
            BoxStandin.sens[2] = 12
            var addr = Driver.address(SL3Settings.property)
            Standin.listeners[SL3Settings.property]?(1, &addr); wait(0.05)
            check("  a change the driver announces: shown at once", shown(), "[5, 7, 12]")
            BoxStandin.takes = false
            m.setSensitivity(deck: 0, step: 3)
            BoxStandin.takes = true
            check("  one the box doesn't take: said, and the value as the box has it", "\(m.notice ?? "nothing"), \(shown())",
                  "The phono sensitivity of \(thisBox.decks[0]) wasn't set: the \(thisBox.name) didn't take the command., [5, 7, 12]")
            BoxStandin.sens = [5, 5, 5]
            // The notice keeps this panel for its 5 s: let it go, so this panel doesn't listen for the shared checks' device.
            wait(5.2)
        }
        // A deck switched: nothing said, and set through the driver's thru property (the status has it).
        BoxStandin.plug(power: false)
        let m = PanelModel(); wait(0.3)
        m.setThru(deck: 1, on: false); wait(0.3); check("a deck switched: what it says", m.notice ?? "nothing", "nothing")
        check("and it switched", "\(Standin.thru.prefix(3))", "[1, 0, 1]")
    }
}
