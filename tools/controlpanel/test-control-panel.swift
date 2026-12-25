// test-control-panel.swift — the control panel on a stand-in driver (make controlpaneltest): its external power row, what
// it says when a deck doesn't switch, what it says about the input (lost input, dropouts, the offset against the early
// read), the window's refreshes, the meters' scale, the input safety offset menu, and why it has no box (the driver, the
// USB registry). No box and no CoreAudio:
// test-control-panel.sh builds it with the app's own source, where the functions below take the place of CoreAudio's, as a
// module's own do over an imported one's.
//   (no arguments)         the checks; PASS or FAIL for each, exit 1 if any failed
//   --picture yes|no <png> [12] the window as it looks with the supply in or out (12: with the macOS 12 views)
//   --picture update|nobox|simulated <png> the firmware update view (a box on 2.31), the notice with no box, or the
//                          window with the driver's simulator in place of the box
//   --facts                the box's BoxModel, one fact a line, as driver-facts.m prints the driver's and device.sh has
//                          the rest (test-control-panel.sh compares them)

import AppKit
import CoreAudio
import SwiftUI

/// The stand-in driver and its box.
enum Standin {
    static var attached = true          // the box on USB: the driver lists its device only then
    static var loaded = true            // the driver's plug-in loaded in coreaudiod
    static var onUSB: Bool?             // the box in the USB registry; nil: as attached (a box the driver lists is on USB)
    static var answers = true           // the box answers a read of its control bytes
    static var power = false
    static var firmware: UInt32 = 50    // 2.50, or 31 for 2.31
    static var stored = false           // the driver's copy of the box's power input, in its status
    static var storedKnown = true       // the driver has read it on this connection (0 in its status until then)
    static var panelUnanswered = false  // the box answers the driver but not the app's own 0x32
    static var deviceID = AudioObjectID(77)
    static var asked = 0
    static var source: [UInt8] = [0, 0, 0]   // each deck's output: 1 = USB audio, 0 = thru
    static var reply: [UInt8]?
    static var dropouts: UInt64 = 0, lost: UInt32 = 0     // the input counts the status gives
    static var simulated: UInt32 = 0                      // the status's simulated: a stand-in for the box (RANE_SIMULATED_*)
    static var model = 0                                  // which of Boxes.all is attached: the driver lists its UID only

    /// The supply plugged in or out: firmware 2.50 reports it by itself, so the driver's copy follows; 2.31 doesn't.
    static func supply(_ on: Bool) { power = on; if firmware >= 50 { stored = on } }
    static func unplug() { attached = false }
    /// The box back on USB: the driver reads its state as it connects.
    static func plug(power on: Bool) { attached = true; power = on; stored = on; storedKnown = answers; deviceID += 1 }

    static func give<T>(_ value: T, _ size: UnsafeMutablePointer<UInt32>, _ out: UnsafeMutableRawPointer) -> OSStatus {
        out.storeBytes(of: value, as: T.self); size.pointee = UInt32(MemoryLayout<T>.size); return noErr
    }
    static func data(_ bytes: [UInt8]) -> Unmanaged<CFData> { Unmanaged.passRetained(Data(bytes) as CFData) }
    static func get(_ s: AudioObjectPropertySelector, _ q: UnsafeRawPointer?, _ size: UnsafeMutablePointer<UInt32>,
                    _ out: UnsafeMutableRawPointer) -> OSStatus {
        switch s {
        case kAudioHardwarePropertyTranslateUIDToDevice:
            let uid = q.map { $0.load(as: CFString.self) as String }
            return give(attached && loaded && uid == Boxes.all[model].deviceUID ? deviceID : 0, size, out)
        case kAudioHardwarePropertyTranslateBundleIDToPlugIn: return give(AudioObjectID(loaded ? 5 : 0), size, out)
        case kAudioDevicePropertyVolumeScalar: return give(Float32(1), size, out)
        case kAudioDevicePropertyVolumeDecibels: return give(Float32(0), size, out)
        case kAudioDevicePropertyMute, kAudioStreamPropertyLatency: return give(UInt32(0), size, out)
        case kAudioDevicePropertyLatency: return give(UInt32(60), size, out)
        case kAudioDevicePropertySafetyOffset: return give(UInt32(72), size, out)
        case kAudioDevicePropertyStreams: return give(AudioObjectID(6), size, out)
        case Driver.propStatus:
            var p = RaneStatusPacket()
            if answers { storedKnown = true }   // the driver's settle check reads it once the box answers
            p.connected = 1; p.sample_rate = 48000; p.version_maj = 2; p.version_min = firmware; p.usb_link = 2; p.thru = (1 - source[0], 1 - source[1], 1 - source[2], 0)
            p.simulated = simulated
            p.in_safety_us = 1500; p.early_read = 1; p.hub_depth = 1; p.ext_power = storedKnown ? (stored ? 2 : 1) : 0
            p.in_dropouts = dropouts; p.in_lost = lost; p.in_lost_at = lost > 0 ? 1797500000 : 0
            withUnsafeMutableBytes(of: &p.serial) { $0.copyBytes(from: Array("SL3.01.00".utf8)) }
            return give(data(withUnsafeBytes(of: &p) { [UInt8]($0) }), size, out)
        case Driver.propHID:
            guard let r = reply else { return kAudioHardwareUnspecifiedError }
            reply = nil; return give(data(r), size, out)
        default: return kAudioHardwareUnknownPropertyError
        }
    }
    static func set(_ s: AudioObjectPropertySelector, _ value: UnsafeRawPointer) -> OSStatus {
        guard s == Driver.propHID else { return noErr }
        let command = [UInt8](value.load(as: Unmanaged<CFData>.self).takeUnretainedValue() as Data)
        // The app may read the control bytes and switch a deck's output, nothing else: this box's other commands can
        // write to it.
        if command[0] == 0x33, command[6] == 1, [8, 14, 20].contains(command[5]), command[7] <= 1 {
            if answers { source[Int(command[5] - 8) / 6] = command[7] }
            reply = answers ? Array(command[0..<5]) + [UInt8](repeating: 0, count: 59) : [UInt8](repeating: 0, count: 64)
            return noErr
        }
        guard command[0] == 0x32 else { fatalError("sent the box command \(command[0])") }
        asked += 1
        var r = [UInt8](repeating: 0, count: 64)   // all zero, as the driver gives where the box doesn't answer
        if answers && !panelUnanswered {
            r.replaceSubrange(0..<5, with: command[0..<5])
            for deck in 0..<3 { r[5 + 3 + 6 * deck] = 5 }
            r[5 + 21] = power ? 1 : 0
        }
        reply = r
        return noErr
    }
}

func AudioObjectGetPropertyData(_ o: AudioObjectID, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ qs: UInt32, _ q: UnsafeRawPointer?,
                                _ size: UnsafeMutablePointer<UInt32>, _ out: UnsafeMutableRawPointer) -> OSStatus { Standin.get(a.pointee.mSelector, q, size, out) }
@discardableResult
func AudioObjectSetPropertyData(_ o: AudioObjectID, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ qs: UInt32, _ q: UnsafeRawPointer?,
                                _ size: UInt32, _ value: UnsafeRawPointer) -> OSStatus { Standin.set(a.pointee.mSelector, value) }
@discardableResult
func AudioObjectAddPropertyListenerBlock(_ o: AudioObjectID, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ q: DispatchQueue?,
                                         _ b: @escaping AudioObjectPropertyListenerBlock) -> OSStatus { noErr }
@discardableResult
func AudioObjectRemovePropertyListenerBlock(_ o: AudioObjectID, _ a: UnsafePointer<AudioObjectPropertyAddress>, _ q: DispatchQueue?,
                                            _ b: @escaping AudioObjectPropertyListenerBlock) -> OSStatus { noErr }

@main
enum ControlPanelTest {
    @MainActor static func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// What the row says: Yes, No or —; "no box" while the panel shows no box.
    @MainActor static func row(_ m: PanelModel) -> String {
        guard case .connected(let box) = m.state else { return "no box" }
        return box.externalPower.map { $0 ? "Yes" : "No" } ?? "—"
    }
    /// What the firmware row says: out of date (red, with the update) or the latest.
    @MainActor static func outdated(_ m: PanelModel) -> String {
        guard case .connected(let box) = m.state else { return "no box" }
        return box.firmwareOutdated ? "out of date" : "latest"
    }
    @MainActor static func main() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)   // the app's meters look for its windows
        setvbuf(stdout, nil, _IOLBF, 0)
        let args = CommandLine.arguments
        if args.count == 2, args[1] == "--facts" { facts(); return }
        Legacy.views = args.count == 5 && args[4] == "12"
        Driver.boxOnUSB = { Standin.onUSB ?? Standin.attached }   // the stand-in box, never this Mac's own USB devices
        if args.count >= 4, args[1] == "--picture", ["update", "nobox", "simulated"].contains(args[2]) {
            switch args[2] {
            case "update":
                Standin.firmware = 31
                Driver.firmwareScript = URL(fileURLWithPath: "/dev/null")   // as in the app, which has the script
            case "nobox": Standin.attached = false
            default: Standin.simulated = UInt32(RANE_SIMULATED)
            }
            picture(power: true, to: args[3]); return
        }
        if args.count >= 4, args[1] == "--picture" { picture(power: args[2] == "yes", to: args[3]); return }
        var failed = 0
        func check(_ what: String, _ got: String, _ want: String) {
            print("\(got == want ? "PASS" : "FAIL")  \(what): \(got)\(got == want ? "" : ", wanted \(want)")"); if got != want { failed += 1 }
        }
        // The power supply row is the driver's status, which the app reads twice a second. Firmware 2.50 reports the
        // supply, so the status follows it; 2.31 doesn't, so the row keeps what the driver read as the box connected, and
        // the firmware row says to update. The app asks the box only for its phono sensitivities, once a connection.
        for (firmware, name) in [(UInt32(50), "2.50"), (31, "2.31")] {
            Standin.firmware = firmware
            for on in [true, false] {
                Standin.plug(power: on)
                let m = PanelModel(); wait(0.3)
                check("\(name): opened with the supply \(on ? "in" : "out")", row(m), on ? "Yes" : "No")
            }
            // (The box connected with the supply out, as the loop above left it.)
            let known = firmware == 31 ? "No" : "Yes"   // 2.31: what the driver read as the box connected
            Standin.supply(true)
            let m = PanelModel(); m.visible = { true }; wait(0.3); check("\(name): plugged in since the box connected, then opened", row(m), known)
            check("\(name): the firmware shown as out of date", outdated(m), firmware == 31 ? "out of date" : "latest")
            Standin.supply(false); wait(0.8); check("\(name): plugged out while open", row(m), "No")
            Standin.supply(true); wait(0.8); check("\(name): plugged in again", row(m), known)
            Standin.asked = 0; wait(5); check("\(name): the box asked again", "\(Standin.asked)", "0")
            Standin.unplug(); wait(0.8); check("\(name): the box unplugged", row(m), "no box")
            Standin.plug(power: false); wait(0.8); check("\(name): back, with the supply out", row(m), "No")
            Standin.answers = false; Standin.unplug(); wait(0.8); Standin.plug(power: true); wait(0.8); check("\(name): back, the box not answering", row(m), "—")
            Standin.answers = true; wait(2.8); check("\(name): then answering", row(m), "Yes")
        }
        // The firmware update view: for a box on older firmware, until "Not Now"; not for one on 2.50.
        do {
            Standin.firmware = 50; Standin.answers = true; Standin.plug(power: true)
            let m = PanelModel(); wait(0.3)
            func updates() -> String { guard case .connected(let b) = m.state else { return "no box" }
                                       return PanelView.showsFirmwareUpdate(b, later: m.updateLater) ? "update view" : "panel" }
            check("a box on 2.50", updates(), "panel")
            Standin.firmware = 31; wait(0.8); check("a box on 2.31", updates(), "update view")
            m.updateLater = true; check("  after Not Now", updates(), "panel")
            m.updateLater = false; Standin.firmware = 50; wait(0.8); check("  updated to 2.50", updates(), "panel")
            // The simulator's banner: the status's simulated, as the driver sets it.
            func simulated() -> String { guard case .connected(let b) = m.state else { return "no box" }
                                         return b.simulated == 0 ? "a box" : b.simulated == UInt32(RANE_SIMULATED_REPLAY) ? "replay" : "simulated" }
            check("a box", simulated(), "a box")
            Standin.simulated = UInt32(RANE_SIMULATED); wait(0.8); check("the driver's simulator", simulated(), "simulated")
            Standin.simulated = UInt32(RANE_SIMULATED_REPLAY); wait(0.8); check("  replaying", simulated(), "replay")
            Standin.simulated = 0; wait(0.8)
        }
        // The app's own read unanswered: the box has settled once the driver says it's connected, so the panel says it
        // didn't answer, and doesn't ask it again on a timer; the power row is the driver's status all along.
        Standin.firmware = 50; Standin.answers = true; Standin.plug(power: true); Standin.panelUnanswered = true
        do {
            let m = PanelModel(); m.visible = { true }; wait(0.3)
            check("the app's own read unanswered, the driver's status says", row(m), "Yes")
            check("  the notice", m.notice ?? "no notice", "The SL 3 didn't answer when its settings were read. Unplug it and plug it in again.")
            Standin.asked = 0; wait(5); check("  times the box is asked again in 5 s", "\(Standin.asked)", "0")
        }
        Standin.panelUnanswered = false
        // A deck the box doesn't switch says so, by its name, for 5 s; one it switches says nothing.
        Standin.answers = true; Standin.plug(power: false)
        let m = PanelModel(); wait(0.3)
        m.setThru(deck: 1, on: false); wait(0.3); check("a deck switched: what it says", m.notice ?? "nothing", "nothing")
        check("and it switched", "\(Standin.source)", "[0, 1, 0]")
        // Another model of the driver attached, with more channels, then the first again, the window laid out each time:
        // the meters sized for the model shown (a meter past the end of its levels traps). The window goes at the end of
        // the pool: kept (as an autoreleased object is, until this function returns), it would draw every meter again in
        // the checks after, and the meters' CPU check would count both windows.
        autoreleasepool {
            Boxes.all = [boxModels[0], biggerModel()]
            let window = NSHostingView(rootView: PanelView(model: m))
            @MainActor func swapTo(_ i: Int) -> String {
                Standin.model = i; Standin.deviceID += 1; wait(0.8)
                window.frame = NSRect(origin: .zero, size: window.fittingSize); window.layoutSubtreeIfNeeded()
                return "\(thisBox.name), \(m.meters.levels.count) levels"
            }
            check("a bigger model attached", swapTo(1), "\(Boxes.all[1].name), \(Boxes.all[1].meterChannels) levels")
            check("  then the first again", swapTo(0), "\(Boxes.all[0].name), \(Boxes.all[0].meterChannels) levels")
            Boxes.all = boxModels
        }
        Standin.answers = false
        for (deck, name) in ["Aux (1/2)", "Left Deck (3/4)", "Right Deck (5/6)"].enumerated() {
            m.setThru(deck: deck, on: true); check("deck \(deck) not switched", m.notice ?? "nothing", "\(name) wasn't switched: the SL 3 didn't take the command.")
        }
        wait(3); m.setThru(deck: 0, on: true); wait(2.5); check("a newer message keeps its own 5 s", m.notice == nil ? "gone" : "shown", "shown")
        wait(3); check("then goes", m.notice == nil ? "gone" : "shown", "gone")
        // What it says about the input: lost input instead of the dropouts it also caused; dropouts alone; nothing.
        Standin.answers = true; Standin.plug(power: false)
        let w = PanelModel(); wait(0.3)
        func said(_ lost: Int, _ dropouts: UInt64, at: Date? = nil, safety: Int = 1500, auto: Int = 1500, early: UInt32 = 1) -> String {
            guard case .connected(var b) = w.state else { return "no box" }
            b.input = BoxState.InputHealth(safetyUs: safety, safetyAutoUs: auto, earlyRead: early, hubs: 1, dropouts: dropouts, lost: lost, lostAt: at)
            return PanelView.warnings(b).joined(separator: " | ")
        }
        check("input lost 3 times, and dropouts", said(3, 40),
              "The Mac missed input from the SL 3 3 times since it was connected. Each time the SL 3's input was silent for a moment. If it keeps happening, quit other apps, then try another USB port.")
        check("input lost once, with its time", String(said(1, 0, at: Date()).prefix(76)),
              "The Mac missed input from the SL 3 once since it was connected, last at \(Date().formatted(date: .omitted, time: .shortened).prefix(4))")
        check("dropouts only", String(said(0, 2).prefix(45)), "Input dropped out 2 times since the SL 3 was ")
        check("neither", said(0, 0), "")
        // The input safety offset against the early read: where it doesn't work, under 8 ms; where it isn't possible (USB 2),
        // under the driver's own offset, a setting kept from an older version, say; at the driver's own, nothing.
        check("the early read not working, at 1.5 ms", said(0, 0, early: 2),
              "Input can't be read early on this Mac, so it can drop out at 1.5 ms. Set the input safety offset to 8 ms.")
        check("on USB 2, a setting of 1.5 ms", said(0, 0, safety: 1500, auto: 6000, early: 3),
              "Input can't be read early on this Mac's USB, so it can drop out at 1.5 ms. Set the input safety offset to 6 ms (default).")
        check("  and at the driver's 6 ms", said(0, 0, safety: 6000, auto: 6000, early: 3), "")
        // The window is told only of a change: refreshing a box that hasn't changed tells it nothing.
        var told = 0
        let watcher = m.objectWillChange.sink { _ in told += 1 }
        m.refresh(); m.refresh(); m.refresh()
        check("three refreshes of a box that hasn't changed: the window told", "\(told)", "0")
        // The box taken away (here firmware 2.31, which doesn't report its supply by itself, is the stand-in's last).
        Standin.unplug(); wait(0.8)
        check("  and of one that has", told > 0 ? "told" : "not told", "told")
        Standin.plug(power: false); wait(0.8)
        watcher.cancel()
        // What a meter tick costs: the window on screen, transparent and out of sight, as the app hosts it; 100 new levels, each
        // drawn; the CPU time they took, printed (the Monterey Mac's top and sample give the real figure). The least of three rounds:
        // on an Apple silicon Mac a round on the efficiency cores takes about twice the CPU time of one on the performance cores
        // (the SL 4's test read about 35 or about 65 ms at random from 1.5.0 on), which says nothing about the drawing.
        let host = NSHostingView(rootView: PanelView(model: m))
        let shown = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: host.fittingSize.width, height: host.fittingSize.height),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        shown.alphaValue = 0; shown.contentView = host; shown.orderFrontRegardless(); wait(0.5)
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        var rounds: [Double] = []
        for _ in 0..<3 {
            let t0 = cpu()
            for i in 0..<100 {
                m.meters.levels = (0..<2 * (thisBox.meterChannels / 2)).map { Float(-50 + (i * 7 + $0 * 5) % 50) }
                RunLoop.main.run(until: Date()); shown.displayIfNeeded()
            }
            rounds.append((cpu() - t0) * 1000)
        }
        let spent = rounds.min()!
        print(String(format: "      100 meter ticks drawn: %.0f ms of CPU (the least of %@)", spent, rounds.map { String(format: "%.0f", $0) }.joined(separator: ", ")))
        // A meter shows its channel's level as a share of its width, and SwiftUI isn't told of a tick: 100 of them take 14 to 18 ms
        // of CPU on an Apple silicon Mac, where through SwiftUI they took 77 to 99. The check is at half the latter.
        let bar = MeterBar(frame: NSRect(x: 0, y: 0, width: 200, height: 6))
        m.meters.attach(bar, channel: 3)
        m.meters.levels[3] = -18.75
        check("a meter at -18.75 dB (the volume slider's half-way) covers half its width", String(format: "%.2f", bar.fraction), "0.50")
        // A level that stays within a pixel (-18.8 dB is 99.76 of 200 pixels and -18.7 dB 100.2, which round to 100, as -18.75
        // does) changes no layer; one that moves more, does.
        let before = bar.commits
        for d: Float in [-18.8, -18.7, -18.8, -18.75] { m.meters.levels[3] = d }
        check("a meter that moves under a pixel: its layers changed", "\(bar.commits - before)", "0")
        m.meters.levels[3] = -20
        check("  and one that moves more: changed", "\(bar.commits - before)", "1")
        check("100 meter ticks cost under 40 ms of CPU here", spent < 40 ? "yes" : String(format: "no, %.0f ms", spent), "yes")
        shown.orderOut(nil)
        // Climbing counts: the window is told when a warning first shows, then not again for 5 s, however often they change.
        Standin.dropouts = 0; Standin.lost = 0; m.refresh()
        told = 0
        let counted = m.objectWillChange.sink { _ in told += 1 }
        for _ in 0..<10 { Standin.dropouts += 7; m.refresh() }
        check("ten refreshes with dropouts climbing: the window told", "\(told)", "1")
        Standin.lost = 3; m.refresh()
        check("  input lost too, within 5 s of that: not yet", "\(told)", "1")
        // With the lost-input warning shown, dropouts climbing change nothing on screen.
        PanelModel.countsEveryForTest = 0; m.refresh(); told = 0
        for _ in 0..<10 { Standin.dropouts += 7; m.refresh() }
        check("  with input lost shown, dropouts climbing: the window told", "\(told)", "0")
        counted.cancel(); Standin.dropouts = 0; Standin.lost = 0; PanelModel.countsEveryForTest = nil; m.refresh()
        // The meters: 20 times a second, falling 180 dB a second.
        check("meter updates a second, and their fall", "\(MeterModel.ticksPerSecond) \(Float(MeterModel.ticksPerSecond) * MeterModel.fallDbPerTick)", "20.0 180.0")
        // The picture of a meter, read along its middle: green up to -12 dB, yellow up to -3 dB, red above, and the track beyond
        // the level. On 200 pixels, -12 dB is at 132 and -3 dB at 182; -1 dB reaches 194 and -20 dB 95.
        func meterPicture(_ db: Float, at xs: [Int]) -> String {
            let v = MeterBar(frame: NSRect(x: 0, y: 0, width: 200, height: 6))
            v.layout(); v.show(db)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext, let root = v.layer else { return "no picture" }
            root.render(in: ctx)
            return xs.map { x -> String in
                guard let c = rep.colorAt(x: x, y: 3)?.usingColorSpace(.deviceRGB) else { return "?" }
                let (r, g, b) = (c.redComponent, c.greenComponent, c.blueComponent)
                if r > 0.7 && g > 0.6 && b < 0.4 { return "yellow" }
                if r > 0.7 && g < 0.5 { return "red" }
                if g > 0.6 && r < 0.5 { return "green" }
                return "track"
            }.joined(separator: " ")
        }
        check("a meter at -1 dB, at 30, 120, 150, 188 and 199 pixels", meterPicture(-1, at: [30, 120, 150, 188, 199]),
              "green green yellow red track")
        check("  and at -20 dB, at 30, 80, 110 and 150", meterPicture(-20, at: [30, 80, 110, 150]), "green green track track")
        check("  and silent (the floor), at 0, 1 and 100", meterPicture(MeterModel.meterFloorDb, at: [0, 1, 100]), "track track track")
        check("meter widths at -64, -40, -32, -18.75, -12, -3 and 0 dB (the volume slider's curve)",
              ([-64, -40, -32, -18.75, -12, -3, 0] as [Float]).map { String(format: "%.2f", MeterBar.fraction($0)) }.joined(separator: " "),
              "0.00 0.14 0.25 0.50 0.66 0.91 1.00")
        // A full-scale signal through the volume at a slider position (the driver's vol_scalar_to_db) fills that much of a meter.
        check("a full-scale signal with the slider at 5%, 20% and 50%: the meter's share",
              ([0.05, 0.2, 0.5] as [Float]).map { s in String(format: "%.2f", MeterBar.fraction(MeterModel.meterFloorDb * (1 - s.squareRoot()))) }
                  .joined(separator: " "), "0.05 0.20 0.50")
        // The input safety offset menu on a USB 2 controller, where the driver chooses 6 ms: the same before a stream has judged
        // the early read (0) as after (3), and after a setting of 2 ms.
        func menu(_ setting: Int, _ early: UInt32) -> String {
            let i = BoxState.InputHealth(safetyUs: setting, safetyAutoUs: 6000, earlyRead: early, hubs: 0, dropouts: 0, lost: 0, lostAt: nil)
            return PanelView.safetyChoices(i).map { PanelView.ms($0) + PanelView.safetyNote($0, i) }.joined(separator: ", ")
        }
        let ehci = "0.5 ms (not recommended), 1 ms (not recommended), 1.5 ms (not recommended), 2 ms (not recommended), 3 ms (not recommended), 4 ms (not recommended), 6 ms (default), 8 ms"
        check("the offsets offered on a USB 2 controller, not judged yet", menu(6000, 0), ehci)
        check("  once a stream has judged it", menu(6000, 3), ehci)
        check("  after a setting of 2 ms", menu(2000, 0), ehci)
        let older = BoxState.InputHealth(safetyUs: 1500, safetyAutoUs: 0, earlyRead: 1, hubs: 1, dropouts: 0, lost: 0, lostAt: nil)
        check("from a driver too old to say: 1.5 ms is the default", PanelView.safetyNote(1500, older), " (default)")
        // The macOS 12 views (Legacy), which a newer Mac doesn't otherwise run: System Preferences' Sound pane, and the window
        // drawn with its own layout (the sections a plain stack, each row an HStack), as tall as the macOS 13 one or taller.
        let drawn13 = render(power: false)
        Legacy.views = true
        check("macOS 12: the Sound pane's link", Driver.soundSettings?.absoluteString ?? "none", "x-apple.systempreferences:com.apple.preference.sound")
        let drawn12 = render(power: false)
        check("macOS 12: the window drawn with its own layout",
              drawn12.map { $0.pixelsWide > 200 && $0.pixelsHigh > 200 && $0.pixelsHigh != drawn13?.pixelsHigh ? "drawn" : "\($0.pixelsWide) x \($0.pixelsHigh)" } ?? "not drawn", "drawn")
        // On macOS 12 the meters line up in one column, as the form lays them out from macOS 13: every deck's meter starts at the
        // same x, inputs and outputs. (A plain row lets each meter start where its deck's name ends.)
        let starts = meterStarts()
        check("macOS 12: every meter starts at the same x",
              starts.isEmpty ? "no meters" : Set(starts).count == 1 ? "yes" : "no, at \(Array(Set(starts)).sorted().map { Int($0) })", "yes")
        Legacy.views = false
        // With no device from the driver: why not, from whether its plug-in is loaded and whether an SL 3 is on USB.
        Standin.answers = true
        let states: [(String, Bool, Bool?, Bool, PanelState)] = [
            ("the driver not loaded, no box on USB", false, false, false, .driverMissing(onUSB: false)),
            ("the driver not loaded, a box on USB", false, true, true, .driverMissing(onUSB: true)),
            ("the driver loaded, a box on USB it doesn't list", true, true, false, .unlisted),
            ("the driver loaded, no box", true, false, false, .noBox),
        ]
        for (what, loaded, usb, attached, want) in states {
            Standin.loaded = loaded; Standin.onUSB = usb; Standin.attached = attached
            let p = PanelModel(); wait(0.3)
            check(what, "\(p.state)", "\(want)")
        }
        Standin.loaded = true; Standin.onUSB = nil; Standin.attached = true
        print("controlpaneltest: \(failed == 0 ? "PASS" : "FAIL")"); exit(failed == 0 ? 0 : 1)
    }
    /// The BoxModel, one fact a line, as driver-facts.m prints the driver's (and device.sh and the plug-in's Info.plist
    /// the rest); the thru line is the control byte the box's file sets for each deck (SL3Controls.source).
    static func facts() {
        let b = thisBox
        print("name \(b.name)")
        print("full name \(b.fullName)")
        print("device uid \(b.deviceUID)")
        print("property prefix \(b.propertyPrefix)")
        print(String(format: "vendor 0x%04x", b.vendorID))
        print("products" + b.productIDs.map { String(format: " 0x%04x", $0) }.joined())
        print("alt products" + b.altProductIDs.map { String(format: " 0x%04x", $0) }.joined())
        print("decks \(b.decks.count)")
        print("thru control bytes" + b.decks.indices.map { " \(SL3Controls.source($0))" }.joined())
        print("meter channels \(b.meterChannels)")
        print("rates" + b.rates.map { " \($0)" }.joined())
        print("app name \(b.appName)")
        print("driver path \(b.driverBundlePath)")
        print("plugin bundle \(b.pluginBundleID)")
    }
    /// A stand-in second model of the driver: the first's row with twice its channels each way, in pairs, and its own UID.
    static func biggerModel() -> BoxModel {
        var row = rane_model_at(0).pointee
        let count = 2 * Int(max(row.nch_in, row.nch_out))
        let names = (0..<count).map { c in "Pair \(c / 2 + 1) In \(c % 2 == 0 ? "L" : "R")" }
        let list = UnsafeMutablePointer<UnsafePointer<CChar>?>.allocate(capacity: names.count)
        for (i, n) in names.enumerated() { list[i] = UnsafePointer(strdup(n)) }
        row.nch_in = UInt8(count); row.nch_out = UInt8(count); row.in_names = UnsafePointer(list); row.out_names = UnsafePointer(list)
        row.title = UnsafePointer(strdup("SL Big")); row.uid = UnsafePointer(strdup("big"))
        let b = thisBox
        return BoxModel(row, family: b.family, driverID: String(cString: kDriverID), pluginBundleID: b.pluginBundleID,
                        driverBundlePath: b.driverBundlePath, propertyPrefix: b.propertyPrefix, vendorID: b.vendorID,
                        loaderTitle: b.loaderTitle, loaderText: b.loaderText, reportNotice: nil)
    }
    /// The window's content, drawn into a PNG without showing it.
    @MainActor static func picture(power: Bool, to path: String) {
        guard let rep = render(power: power), let png = rep.representation(using: .png, properties: [:]),
              (try? png.write(to: URL(fileURLWithPath: path))) != nil else { exit(1) }
        print("wrote \(path)")
    }
    /// The window's content, laid out in a window that isn't shown.
    @MainActor static func laidOut(power: Bool) -> NSView {
        // The box plugged in again with the supply as asked, unless it's to be drawn with no box (--picture nobox).
        if Standin.attached { Standin.plug(power: power) }
        let model = PanelModel(); wait(0.3)
        let silent = MeterModel.meterFloorDb
        model.meters.levels = [silent, silent, -6, -9, silent, silent, silent, silent, -2, -14, silent, silent]   // a track playing on the left deck
        let view = NSHostingView(rootView: PanelView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "SL 3 Control Panel"; window.contentView = view; window.setContentSize(view.fittingSize); view.layoutSubtreeIfNeeded(); wait(1)
        return view
    }
    /// Where each meter starts in the window: its bar's left edge, rounded to a point.
    @MainActor static func meterStarts() -> [CGFloat] {
        var starts: [CGFloat] = []
        func walk(_ v: NSView) {
            if v is MeterBar { starts.append(v.convert(v.bounds, to: nil).minX.rounded()) }
            v.subviews.forEach(walk)
        }
        walk(laidOut(power: false))
        return starts
    }
    /// The window's content, drawn.
    @MainActor static func render(power: Bool) -> NSBitmapImageRep? {
        let view = laidOut(power: power)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
}
