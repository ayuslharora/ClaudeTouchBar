import AppKit

/// One warm accent on warm neutrals, in the spirit of Claude's own apps.
/// Clay is the only accent: it marks Claude at work, the mic, and the main action.
enum Theme {
    private static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static let ivory = hex(0xFAF9F5)        // main text
    static let stone = hex(0xB0AEA5)        // quiet text
    static let sand = hex(0xD9D2C0)         // the weekly limit
    static let clay = hex(0xD97757)         // accent
    static let clayDeep = hex(0xC6613F)     // accent behind ivory text
    static let surface = hex(0x3D3D3A)      // buttons
    static let track = hex(0x34332F)        // the empty part of the ring
    static let alarm = hex(0xFF5A4A)        // almost out

    /// Menlo: what Claude Code looks like in VS Code's terminal on a Mac.
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Menlo-Bold" : "Menlo-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    /// The star that turns beside the text while Claude is busy.
    private static let star = ["·", "✢", "✳", "✶", "✻", "✽", "✻", "✶", "✳", "✢"].map { $0 + "\u{FE0E}" }

    static func line(_ text: String, size: CGFloat = 13, color: NSColor, busy tick: Int? = nil) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        p.tabStops = [NSTextTab(textAlignment: .center, location: 8), NSTextTab(textAlignment: .left, location: 22)]
        let out = NSMutableAttributedString()
        if let tick {
            out.append(NSAttributedString(string: "\t\(star[tick % star.count])\t", attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: clay]))
        }
        out.append(NSAttributedString(string: text, attributes: [.font: font(size), .foregroundColor: color]))
        out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: out.length))
        return out
    }
}
