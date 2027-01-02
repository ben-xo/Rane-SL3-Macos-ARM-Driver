// SL3Panel.swift — the Rane SL 3's part of its Control Panel: what the box is, and its own rows. The rest of the app,
// the same in every Rane driver, is tools/controlpanel/RanePanel.swift.

import CoreAudio
import SwiftUI

/// The SL 3's settings, through the driver's settings property ('sl3c'): each deck's phono sensitivity step, 0-15 for
/// 2.5 + 0.5 n mV, which the box keeps in its EEPROM (its control bytes 3, 9, 15). The driver reads them from the box and
/// announces a change, so the panel sends the box no command of its own.
enum SL3Settings {
    static let property = Driver.fourCC(thisBox.propertyPrefix + "c")
    static let sensitivitySteps = 16

    /// Each deck's phono sensitivity step, as the driver last read it; nil if it doesn't know them.
    static func sensitivities(_ dev: AudioObjectID) -> [Int]? {
        var addr = Driver.address(property)
        var data: Unmanaged<CFData>?
        var size = UInt32(MemoryLayout<Unmanaged<CFData>?>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &data) == noErr,
            let bytes = data?.takeRetainedValue() as Data?, bytes.count == thisBox.decks.count
        else { return nil }
        return bytes.map { Int($0) }
    }
    /// Set a deck's phono sensitivity step ([deck, step]). True if the box took it.
    static func setSensitivity(_ dev: AudioObjectID, deck: Int, step: Int) -> Bool {
        var addr = Driver.address(property)
        let cfIn = Data([UInt8(deck), UInt8(step)]) as CFData
        var ref = Unmanaged.passUnretained(cfIn)   // the property's value is the CFDataRef itself
        return withExtendedLifetime(cfIn) {
            AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Unmanaged<CFData>>.size), &ref)
        } == noErr
    }
}

/// From the driver's model row (plugin/SL3Models.h, through SL3Panel-Bridging.h), with the driver's own names, which
/// tools/device.sh (APP_NAME, DRIVER_PATH, REPO) and the plug-in's Info.plist (its bundle ID) also hold, and the panel's wording.
/// controlpaneltest compares the result with what the driver serves (driver-facts.m).
let boxModels = (0..<rane_model_count()).map { i in
    BoxModel(
        rane_model_at(i).pointee, family: "SL 3",
        driverID: String(cString: kDriverID), pluginBundleID: "io.github.pepeleedj.sl3device",
        driverBundlePath: "/Library/Audio/Plug-Ins/HAL/SL3Device.driver", propertyPrefix: "sl3",
        projectPage: URL(string: "https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver")!, vendorID: Int(SL3_VID),
        // With no firmware running, the box is the EZ-USB's default device: it passes no audio until its firmware is written
        // again.
        loaderTitle: "The SL 3's firmware isn't running", loaderText: "It passes no audio until its firmware is restored.",
        reportNotice: nil,
        // The phono sensitivities: the driver's settings property, not its status; it announces a change ('sl3c').
        readOwn: { dev in SL3Settings.sensitivities(dev) }, ownProperty: "c")
}

extension PanelModel {
    /// Set a deck's phono sensitivity step (0-15), which the box keeps in its EEPROM, then show what the box has. Say so if
    /// it didn't take it, as the picker then only goes back.
    func setSensitivity(deck: Int, step: Int) {
        guard let dev = device, (0..<SL3Settings.sensitivitySteps).contains(step) else { return }
        if !SL3Settings.setSensitivity(dev, deck: deck, step: step) {
            show("The phono sensitivity of \(thisBox.decks[deck]) wasn't set: the \(thisBox.name) didn't take the command.")
        }
        readOwnAgain()
    }
}

extension PanelView {
    /// The SL 3's own section: its Decks, as a table that holds the thru switches (deckTable).
    func boxSections(_ box: BoxState) -> some View {
        decksSection(
            box, switches: false,
            footer: "The box keeps each deck's phono sensitivity itself, in its memory."
        ) {
            deckTable(box)
        }
    }

    /// The decks as a table, one row each: the LINE/PHONO switch, the output source and the phono sensitivity.
    @ViewBuilder
    func deckTable(_ box: BoxState) -> some View {
        // The column headings.
        deckRow(Text("Deck"), Text("Input"), Text("Output"), Text("Phono sensitivity"))
            .font(.caption)
            .foregroundStyle(.secondary)
        // One row per deck.
        ForEach(thisBox.decks.indices, id: \.self) { deck in
            deckRow(Text(thisBox.decks[deck]), deckInput(box, deck: deck), outputPicker(box, deck: deck), sensitivityPicker(box, deck: deck))
        }
    }
    /// A row of the deck table: its first three columns as wide as their widest cells need, the last at the trailing edge.
    private func deckRow<Deck: View, Input: View, Output: View, Sensitivity: View>(
        _ deck: Deck, _ input: Input, _ output: Output, _ sensitivity: Sensitivity
    ) -> some View {
        HStack(spacing: 12) {
            deck.frame(width: 110, alignment: .leading)
            input.frame(width: 44, alignment: .leading)
            output.frame(width: 100, alignment: .leading)
            sensitivity.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .panelRow()
    }

    /// A deck's LINE/PHONO switch, as the box reports it.
    private func deckInput(_ box: BoxState, deck: Int) -> some View {
        Text(box.phono[deck] ? "Phono" : "Line")
            .foregroundStyle(.secondary)
    }

    /// A deck's output source: USB audio or thru.
    private func outputPicker(_ box: BoxState, deck: Int) -> some View {
        Picker(
            "\(thisBox.decks[deck]) output",
            selection: Binding(
                get: { box.thru[deck] },
                set: { model.setThru(deck: deck, on: $0) })
        ) {
            Text("USB").tag(false)
            Text("Thru").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    /// A deck's phono sensitivity, 2.5 to 10 mV; shown as "—" (and disabled) until the box has answered.
    @ViewBuilder
    private func sensitivityPicker(_ box: BoxState, deck: Int) -> some View {
        let step = box.own?[deck]
        ChoiceMenu(
            title: "\(thisBox.decks[deck]) phono sensitivity", choices: (step == nil ? [-1] : []) + Array(0..<SL3Settings.sensitivitySteps),
            selection: Binding(get: { step ?? -1 }, set: { model.setSensitivity(deck: deck, step: $0) })
        ) { $0 < 0 ? "—" : String(format: "%.1f mV", 2.5 + 0.5 * Double($0)) }
        .fixedSize()
        .disabled(step == nil)
    }
}
