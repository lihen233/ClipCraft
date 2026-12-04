import AppKit
import Foundation

extension HotkeyShortcut {
    /// A valid global shortcut requires at least one primary modifier (⌘, ⌥, or ⌃)
    /// so bare keys or Shift+letter never hijack normal typing.
    public var isValid: Bool {
        let primaryMask = Self.commandModifierMask | Self.optionModifierMask | Self.controlModifierMask
        return (modifiers & primaryMask) != 0
    }

    public var displayString: String {
        var result = ""
        if (modifiers & Self.controlModifierMask) != 0 { result.append("⌃") }
        if (modifiers & Self.optionModifierMask) != 0 { result.append("⌥") }
        if (modifiers & Self.commandModifierMask) != 0 { result.append("⌘") }
        if (modifiers & Self.shiftModifierMask) != 0 { result.append("⇧") }
        result.append(Self.keyLabel(for: keyCode))
        return result
    }

    public var menuKeyEquivalent: String {
        Self.menuEquivalent(for: keyCode)
    }

    public var eventModifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if (modifiers & Self.commandModifierMask) != 0 { flags.insert(.command) }
        if (modifiers & Self.shiftModifierMask) != 0 { flags.insert(.shift) }
        if (modifiers & Self.optionModifierMask) != 0 { flags.insert(.option) }
        if (modifiers & Self.controlModifierMask) != 0 { flags.insert(.control) }
        return flags
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= commandModifierMask }
        if flags.contains(.shift) { mask |= shiftModifierMask }
        if flags.contains(.option) { mask |= optionModifierMask }
        if flags.contains(.control) { mask |= controlModifierMask }
        return mask
    }

    private static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "↵"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "⇥"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "⌫"
        case 53: return "Esc"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 109: return "F10"
        case 111: return "F12"
        case 117: return "⌦"
        case 118: return "F4"
        case 120: return "F2"
        case 122: return "F1"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key\(keyCode)"
        }
    }

    private static func menuEquivalent(for keyCode: UInt32) -> String {
        switch keyCode {
        case 49: return " "
        case 36: return "\r"
        case 48: return "\t"
        case 51: return "\u{8}"
        default:
            let label = keyLabel(for: keyCode)
            return label.count == 1 ? label.lowercased() : ""
        }
    }
}
