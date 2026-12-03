import AppKit

enum Theme {
    static let paper = NSColor(srgbRed: 0xF8 / 255, green: 0xFA / 255, blue: 0xFC / 255, alpha: 1)
    static let grid = NSColor(srgbRed: 0xE2 / 255, green: 0xE8 / 255, blue: 0xF0 / 255, alpha: 1)
    static let ink = NSColor(srgbRed: 0x0F / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 1)
    static let cobalt = NSColor(srgbRed: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255, alpha: 1)
    static let crimson = NSColor(srgbRed: 0xDC / 255, green: 0x26 / 255, blue: 0x26 / 255, alpha: 1)
    static let emerald = NSColor(srgbRed: 0x04 / 255, green: 0x78 / 255, blue: 0x57 / 255, alpha: 1)
    static let slate = NSColor(srgbRed: 0x64 / 255, green: 0x74 / 255, blue: 0x8B / 255, alpha: 1)

    static func font(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont(name: "HelveticaNeue", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func boldFont(size: CGFloat) -> NSFont {
        NSFont(name: "HelveticaNeue-Bold", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: .semibold)
    }
}
