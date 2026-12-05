import Foundation

/// Translates a native key event into the keys the editor understands.
/// Letters map by key code so a Japanese input source does not change them;
/// `=` and `#` decode from the produced character first, which is how JIS
/// keyboards deliver Shift+minus and Shift+3.
public enum EditorKeyDecoder {
    public static func key(keyCode: UInt16, characters: String, shift: Bool) -> EditorKey? {
        if characters == "=" { return .equals }
        if characters == "#" { return .hash }

        switch keyCode {
        case 36, 76: return .returnKey
        case 53: return .escape
        case 48: return .tab(shift: shift)
        case 51: return .backspace
        case 117: return .forwardDelete
        case 123: return .arrowLeft
        case 124: return .arrowRight
        case 125: return .arrowDown
        case 126: return .arrowUp
        case 49: return .space
        // , and . decode by key code so Shift and non-US layouts keep them.
        case 43: return .comma
        case 47: return .period
        case 27:
            // JIS puts `=` on Shift+minus. An input method may report no
            // character at all, so fall back to the key code.
            if shift, characters.isEmpty || characters == "-" { return .equals }
            return characters.isEmpty || characters == "-" ? .minus : nil
        case 24:
            // ANSI `=` is caught above. Other layouts put `^` or `~` here,
            // and those are not a bond symbol.
            return characters.isEmpty ? .equals : nil
        case 20:
            return shift ? .hash : .digit(3)
        case 18: return .digit(1)
        case 19: return .digit(2)
        case 21: return .digit(4)
        case 22: return .digit(6)
        case 23: return .digit(5)
        case 25: return .digit(9)
        case 26: return .digit(7)
        case 28: return .digit(8)
        case 29: return .digit(0)
        case 82: return .digit(0)
        case 83: return .digit(1)
        case 84: return .digit(2)
        case 85: return .digit(3)
        case 86: return .digit(4)
        case 87: return .digit(5)
        case 88: return .digit(6)
        case 89: return .digit(7)
        case 91: return .digit(8)
        case 92: return .digit(9)
        default:
            return letters[keyCode].map(EditorKey.letter)
        }
    }

    /// ANSI letter key codes.
    private static let letters: [UInt16: Character] = [
        0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h",
        34: "i", 38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o",
        35: "p", 12: "q", 15: "r", 1: "s", 17: "t", 32: "u", 9: "v",
        13: "w", 7: "x", 16: "y", 6: "z"
    ]
}
