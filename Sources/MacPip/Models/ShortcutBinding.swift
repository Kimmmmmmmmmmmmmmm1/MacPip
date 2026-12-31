import CoreGraphics
import Foundation

struct ShortcutBinding: Codable, Equatable, Hashable, Sendable {
    static let relevantModifierFlags: CGEventFlags = [
        .maskCommand, .maskShift, .maskControl, .maskAlternate
    ]

    static let defaultDropShortcut = ShortcutBinding(
        keyCode: nil,
        modifiersRaw: CGEventFlags([.maskCommand, .maskShift]).rawValue
    )

    let keyCode: Int64?
    let modifiersRaw: UInt64

    init(keyCode: Int64?, modifiersRaw: UInt64) {
        self.keyCode = keyCode
        self.modifiersRaw = CGEventFlags(rawValue: modifiersRaw)
            .intersection(Self.relevantModifierFlags)
            .rawValue
    }

    var cgModifiers: CGEventFlags {
        CGEventFlags(rawValue: modifiersRaw).intersection(Self.relevantModifierFlags)
    }

    var isModifierOnly: Bool {
        keyCode == nil
    }

    var displayString: String {
        var parts: [String] = []
        let flags = cgModifiers
        if flags.contains(.maskControl) { parts.append("⌃") }
        if flags.contains(.maskAlternate) { parts.append("⌥") }
        if flags.contains(.maskShift) { parts.append("⇧") }
        if flags.contains(.maskCommand) { parts.append("⌘") }

        if let keyCode {
            parts.append(Self.keyName(for: keyCode))
        }

        return parts.isEmpty ? "미지정" : parts.joined(separator: " + ")
    }

    private static func keyName(for keyCode: Int64) -> String {
        switch keyCode {
        case 0: "A"
        case 1: "S"
        case 2: "D"
        case 3: "F"
        case 4: "H"
        case 5: "G"
        case 6: "Z"
        case 7: "X"
        case 8: "C"
        case 9: "V"
        case 11: "B"
        case 12: "Q"
        case 13: "W"
        case 14: "E"
        case 15: "R"
        case 16: "Y"
        case 17: "T"
        case 18: "1"
        case 19: "2"
        case 20: "3"
        case 21: "4"
        case 22: "6"
        case 23: "5"
        case 24: "="
        case 25: "9"
        case 26: "7"
        case 27: "-"
        case 28: "8"
        case 29: "0"
        case 30: "]"
        case 31: "O"
        case 32: "U"
        case 33: "["
        case 34: "I"
        case 35: "P"
        case 36: "Enter"
        case 37: "L"
        case 38: "J"
        case 39: "'"
        case 40: "K"
        case 41: ";"
        case 42: "\\"
        case 43: ","
        case 44: "/"
        case 45: "N"
        case 46: "M"
        case 47: "."
        case 48: "Tab"
        case 49: "Space"
        case 50: "`"
        case 51: "Delete"
        case 53: "ESC"
        case 76: "Enter"
        case 122: "F1"
        case 120: "F2"
        case 99: "F3"
        case 118: "F4"
        case 96: "F5"
        case 97: "F6"
        case 98: "F7"
        case 100: "F8"
        case 101: "F9"
        case 109: "F10"
        case 103: "F11"
        case 111: "F12"
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        default: "Key(\(keyCode))"
        }
    }
}

enum StackModifierPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case command
    case option
    case control
    case commandOption
    case commandControl

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .command: "⌘ + 방향키"
        case .option: "⌥ + 방향키"
        case .control: "⌃ + 방향키"
        case .commandOption: "⌘⌥ + 방향키"
        case .commandControl: "⌘⌃ + 방향키"
        }
    }

    var shortLabel: String {
        switch self {
        case .command: "⌘"
        case .option: "⌥"
        case .control: "⌃"
        case .commandOption: "⌘⌥"
        case .commandControl: "⌘⌃"
        }
    }

    var cgFlags: CGEventFlags {
        switch self {
        case .command: .maskCommand
        case .option: .maskAlternate
        case .control: .maskControl
        case .commandOption: [.maskCommand, .maskAlternate]
        case .commandControl: [.maskCommand, .maskControl]
        }
    }
}

struct ExcludedApp: Codable, Equatable, Identifiable, Hashable, Sendable {
    let bundleID: String
    let appName: String

    var id: String { bundleID }
}
