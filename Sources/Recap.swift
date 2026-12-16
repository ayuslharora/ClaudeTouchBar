import AppKit

/// Finds the recap Claude Code writes after you have been away for a few minutes.
/// It only reads the end of the session's own log, takes the recap line and keeps nothing else.
enum Recap {
    private static let queue = DispatchQueue(label: "recap")

    static func find(in path: String, after since: Date, done: @escaping (String?) -> Void) {
        queue.async {
            let text = latest(in: path, after: since)
            DispatchQueue.main.async { done(text) }
        }
    }

    private static func latest(in path: String, after since: Date) -> String? {
        guard let f = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? f.close() }
        let size = (try? f.seekToEnd()) ?? 0
        try? f.seek(toOffset: size > 262_144 ? size - 262_144 : 0)
        guard let data = try? f.readToEnd() else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let mark = Data(#""subtype":"away_summary""#.utf8)
        for line in data.split(separator: 10).reversed() where line.range(of: mark) != nil {
            guard let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  d["type"] as? String == "system", d["subtype"] as? String == "away_summary",
                  let stamp = d["timestamp"] as? String, let at = iso.date(from: stamp) else { continue }
            guard at > since, let raw = d["content"] as? String else { return nil }
            let text = raw.replacingOccurrences(of: #"\s*\([^()]*/config\)\s*$"#, with: "", options: .regularExpression)
                .components(separatedBy: .newlines).joined(separator: " ")
            return text.isEmpty ? nil : text
        }
        return nil
    }
}

/// A line of text that glides left in an endless loop, like a news ticker.
/// The system animates it, so it stays smooth and costs this app almost nothing.
final class Ticker: NSView {
    private static let speed: CGFloat = 42          // points a second
    private let strip = CALayer(), fade = CAGradientLayer()

    var text: String? {
        didSet { if text != oldValue { rebuild() } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        strip.anchorPoint = .zero
        layer?.addSublayer(strip)
        fade.startPoint = CGPoint(x: 0, y: 0.5); fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        fade.locations = [0, 0.035, 0.965, 1]
        layer?.mask = fade
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard fade.frame != bounds else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        fade.frame = bounds
        CATransaction.commit()
        rebuild()
    }

    override func viewDidMoveToWindow() {               // animations are dropped when the bar is hidden
        super.viewDidMoveToWindow()
        if window != nil { rebuild() }
    }

    private func rebuild() {
        strip.removeAllAnimations()
        strip.contents = nil
        setAccessibilityLabel(text)
        guard let text, bounds.width > 0 else { return }
        // One lap is the star, the text and a gap. Enough laps are drawn to always fill the view.
        let lap = NSMutableAttributedString(string: "✻\u{FE0E} ", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Theme.clay])
        lap.append(NSAttributedString(string: text, attributes: [.font: Theme.font(13), .foregroundColor: Theme.ivory]))
        let size = lap.size(), step = ceil(size.width) + 48
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let laps = still ? 1 : Int(ceil(bounds.width / step)) + 1
        let image = NSImage(size: NSSize(width: step * CGFloat(laps), height: bounds.height), flipped: false) { r in
            for i in 0..<laps { lap.draw(at: NSPoint(x: step * CGFloat(i), y: (r.height - size.height) / 2)) }
            return true
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.contentsScale = 2
        strip.contents = image.layerContents(forContentsScale: 2)
        strip.frame = NSRect(origin: NSPoint(x: 16, y: 0), size: image.size)
        CATransaction.commit()
        guard !still else { return }
        let glide = CABasicAnimation(keyPath: "position.x")
        glide.fromValue = 16; glide.toValue = 16 - step
        glide.duration = CFTimeInterval(step / Ticker.speed)
        glide.repeatCount = .infinity
        glide.isRemovedOnCompletion = false
        strip.add(glide, forKey: "glide")
    }
}
