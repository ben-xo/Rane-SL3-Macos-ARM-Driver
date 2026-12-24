// SL3Panel.swift — the Rane SL 3's part of its Control Panel: what the box is, and its own rows. The rest of the app,
// the same in every Rane driver, is tools/controlpanel/RanePanel.swift.

import CoreAudio
import SwiftUI

/// The SL 3's control bytes (HID 0x32 reads all 22, 0x33 [first, count, values...] writes a range): a block of six per
/// deck, in the box's order Aux, Left, Right (docs/SL3-COMMANDS.md, "Control bytes"; the driver's SL3_CTL_*).
enum SL3Controls {
    static let cmdGet: UInt8 = 0x32   // reply [5..26] the 22 control bytes
    static let cmdSet: UInt8 = 0x33   // [5] first index, [6] count, [7...] values
    static let length = 22
    /// A deck's phono sensitivity, 0-15 for 2.5 + 0.5 n mV, kept in the box's EEPROM: bytes 3, 9, 15.
    static func sensitivity(_ deck: Int) -> UInt8 { UInt8(3 + 6 * deck) }
    /// A deck's output source, 1 = USB audio, 0 = analogue thru: bytes 8, 14, 20.
    static func source(_ deck: Int) -> UInt8 { UInt8(3 + 6 * deck + 5) }
    static let sensitivitySteps = 16

    /// Set one control byte. True if the box took it.
    static func set(_ dev: AudioObjectID, _ index: UInt8, _ value: UInt8) -> Bool {
        Driver.command(dev, cmdSet, [index, 1, value]) != nil
    }
    /// Each deck's phono sensitivity step, from the box's control bytes; nil if it didn't answer.
    static func sensitivities(_ dev: AudioObjectID) -> [Int]? {
        guard let reply = Driver.command(dev, cmdGet), reply.count >= 5 + length else { return nil }
        return thisBox.decks.indices.map { Int(reply[5 + Int(sensitivity($0))]) }
    }
}

/// From the driver's model row (plugin/SL3Models.h, through SL3Panel-Bridging.h), with the driver's own names, which
/// tools/device.sh (APP_NAME, DRIVER_PATH) and the plug-in's Info.plist (its bundle ID) also hold, and the panel's wording.
/// controlpaneltest compares the result with what the driver serves (driver-facts.m).
let boxModels = (0..<rane_model_count()).map { i in BoxModel(
    rane_model_at(i).pointee, family: "SL 3",
    driverID: String(cString: kDriverID), pluginBundleID: "io.github.pepeleedj.sl3device",
    driverBundlePath: "/Library/Audio/Plug-Ins/HAL/SL3Device.driver", propertyPrefix: "sl3", vendorID: Int(SL3_VID),
    // With no firmware running, the box is the EZ-USB's default device: it passes no audio until its firmware is written
    // again.
    loaderTitle: "The SL 3's firmware isn't running", loaderText: "It passes no audio until its firmware is restored.",
    called: ["Aux", "the left deck", "the right deck"],
    reportNotice: nil,
    // The phono sensitivities, which only the box's control bytes hold (not the driver's status).
    readOwn: { dev in SL3Controls.sensitivities(dev) },
    // A deck's thru is its output-source control byte (0 = thru, 1 = USB audio), not a Hidi note.
    setThru: { dev, deck, on in SL3Controls.set(dev, SL3Controls.source(deck), on ? 0 : 1) }) }

extension PanelModel {
    /// Set a deck's phono sensitivity step (0-15), which the box keeps in its EEPROM, then read the control bytes back to
    /// show what the box took.
    func setSensitivity(deck: Int, step: Int) {
        guard let dev = device, (0..<SL3Controls.sensitivitySteps).contains(step) else { return }
        _ = SL3Controls.set(dev, SL3Controls.sensitivity(deck), UInt8(step))
        readOwnAgain()
    }
}

extension PanelView {
    /// The SL 3's own section: its Decks, as a table that holds the thru switches (deckTable).
    func boxSections(_ box: BoxState) -> some View {
        decksSection(box, switches: false,
                     footer: "Input is each deck's LINE / PHONO switch on the box. The box keeps each deck's phono sensitivity itself, in its memory.") {
            deckTable(box)
        }
    }

    /// The decks as a table, one row each: the LINE/PHONO switch, the output source and the phono sensitivity.
    @ViewBuilder
    func deckTable(_ box: BoxState) -> some View {
        // Grid, which sizes each column to its widest cell: macOS 13 and later. On macOS 12, rows of the
        // same cells with fixed column widths.
        if #available(macOS 13, *), !Legacy.views {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                // The column headings.
                GridRow {
                    Text("Deck")
                    Text("Input")
                    Text("Output")
                    Text("Phono sensitivity")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                // One row per deck.
                ForEach(thisBox.decks.indices, id: \.self) { deck in
                    GridRow {
                        Text(thisBox.decks[deck].name)
                        deckInput(box, deck: deck)
                        outputPicker(box, deck: deck)
                        sensitivityPicker(box, deck: deck)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                // The column headings.
                HStack(spacing: 12) {
                    Text("Deck").frame(width: Self.deckGridWidths[0], alignment: .leading)
                    Text("Input").frame(width: Self.deckGridWidths[1], alignment: .leading)
                    Text("Output").frame(width: Self.deckGridWidths[2], alignment: .leading)
                    Text("Phono sensitivity")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                // One row per deck.
                ForEach(thisBox.decks.indices, id: \.self) { deck in
                    HStack(spacing: 12) {
                        Text(thisBox.decks[deck].name).frame(width: Self.deckGridWidths[0], alignment: .leading)
                        deckInput(box, deck: deck).frame(width: Self.deckGridWidths[1], alignment: .leading)
                        outputPicker(box, deck: deck).frame(width: Self.deckGridWidths[2], alignment: .leading)
                        sensitivityPicker(box, deck: deck)
                    }
                }
            }
        }
    }
    /// The deck table's first three columns on macOS 12 (deck, input, output), wide enough for their
    /// widest cells.
    static let deckGridWidths: [CGFloat] = [110, 44, 100]

    /// A deck's LINE/PHONO switch, as the box reports it.
    private func deckInput(_ box: BoxState, deck: Int) -> some View {
        Text(box.phono[deck] ? "Phono" : "Line")
            .foregroundStyle(.secondary)
    }

    /// A deck's output source: USB audio or thru.
    private func outputPicker(_ box: BoxState, deck: Int) -> some View {
        Picker("\(thisBox.decks[deck].name) output", selection: Binding(get: { box.thru[deck] },
                                                                        set: { model.setThru(deck: deck, on: $0) })) {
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
        Picker("\(thisBox.decks[deck].name) phono sensitivity",
               selection: Binding(get: { step ?? -1 }, set: { model.setSensitivity(deck: deck, step: $0) })) {
            if step == nil { Text("—").tag(-1) }
            ForEach(0..<SL3Controls.sensitivitySteps, id: \.self) { n in
                Text(String(format: "%.1f mV", 2.5 + 0.5 * Double(n))).tag(n)
            }
        }
        .labelsHidden()
        .fixedSize()
        .disabled(step == nil)
    }
}
