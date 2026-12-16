import AppKit

/// Plan limits, saved by scripts/limits.sh from what Claude Code gives its status line.
/// Only percentages and reset times are stored. Nothing is fetched.
final class Limits {
    struct Window { var used: Double; var resets: Date }

    private(set) var fiveHour: Window?
    private(set) var week: Window?
    private(set) var savedAt: Date?
    private let path = HookServer.dir + "/limits.json"
    private var checkedAt = Date.distantPast

    /// Cheap to call often: looks at the file at most every 2 seconds.
    func refresh() {
        guard Date().timeIntervalSince(checkedAt) > 2 else { return }
        checkedAt = Date()
        guard let m = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              m != savedAt, let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        savedAt = m
        func window(_ key: String) -> Window? {
            guard let w = root[key] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                  let at = (w["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: min(max(used, 0), 100), resets: Date(timeIntervalSince1970: at))
        }
        // A window Claude Code leaves out keeps its last known value until it resets.
        fiveHour = window("five_hour") ?? fiveHour
        week = window("seven_day") ?? week
    }

    /// Percentage left now: 100 once the window has reset, nil if never known.
    static func remaining(_ w: Window?) -> Double? { w.map { $0.resets > Date() ? 100 - $0.used : 100 } }

    /// Older than 30 minutes: shown dimmed.
    var stale: Bool { savedAt.map { Date().timeIntervalSince($0) > 1800 } ?? true }

    private static func countdown(_ d: Date) -> String {
        let m = max(1, Int(d.timeIntervalSinceNow / 60))
        return m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
    }

    /// Centre of the ring: time until the 5-hour limit resets.
    var center: String {
        guard let w = fiveHour, w.resets > Date() else { return "5h" }
        let m = max(1, Int(w.resets.timeIntervalSinceNow / 60))
        return m < 60 ? "\(m)m" : "\(m / 60)h"
    }

    /// The exact numbers, shown after a tap. Each percentage has the colour of its part of
    /// the ring; reset times are quieter.
    var details: NSAttributedString {
        guard fiveHour != nil || week != nil else {
            return Theme.line("No limits yet. Send Claude a message first", size: 12, color: Theme.ivory)
        }
        let out = NSMutableAttributedString()
        func add(_ text: String, _ size: CGFloat, _ color: NSColor, bold: Bool = false) {
            out.append(NSAttributedString(string: text, attributes: [.font: Theme.font(size, bold: bold), .foregroundColor: color]))
        }
        func block(_ name: String, _ w: Window?, _ color: NSColor, _ when: (Date) -> String) {
            guard let w, let r = Limits.remaining(w) else { return }
            if out.length > 0 { add("   ", 12, Theme.ivory) }
            add(name + " ", 12, Theme.ivory)
            add("\(Int(r.rounded()))%", 12, r <= 10 ? Theme.alarm : color, bold: true)
            add(" left ", 12, Theme.ivory)
            if w.resets > Date() { add("resets \(when(w.resets))", 11, Theme.stone) }
        }
        block("5h", fiveHour, Theme.clay) { Limits.countdown($0) }
        block("Week", week, Theme.sand) {
            let day = DateFormatter(), time = DateFormatter()
            day.setLocalizedDateFormatFromTemplate("EEE"); time.setLocalizedDateFormatFromTemplate("j:mm")
            return (day.string(from: $0) + " " + time.string(from: $0)).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        return out
    }

    // MARK: the ring

    static let size = NSSize(width: 36, height: 30)

    /// Works like a fuel gauge: full when nothing is used, draining back to the left.
    /// Upper 75% of the circle is the 5-hour limit, lower 25% the weekly one.
    /// Either turns red at 10% left.
    func ring() -> NSImage {
        let five = Limits.remaining(fiveHour), wk = Limits.remaining(week), text = center, dim = stale
        return NSImage(size: Limits.size, flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY), r: CGFloat = 12.5, gap: CGFloat = 9
            func arc(_ from: CGFloat, _ to: CGFloat, _ clockwise: Bool, _ color: NSColor) {
                let p = NSBezierPath(); p.lineWidth = 4
                p.appendArc(withCenter: c, radius: r, startAngle: from, endAngle: to, clockwise: clockwise)
                color.setStroke(); p.stroke()
            }
            func band(_ from: CGFloat, _ span: CGFloat, _ clockwise: Bool, _ left: Double?, _ color: NSColor) {
                let sign: CGFloat = clockwise ? -1 : 1
                arc(from, from + sign * span, clockwise, Theme.track)
                guard let left, left > 0 else { return }
                let tint = left <= 10 ? Theme.alarm : color
                arc(from, from + sign * span * CGFloat(max(left, 3) / 100), clockwise, tint.withAlphaComponent(dim ? 0.5 : 1))
            }
            band(225 - gap, 270 - 2 * gap, true, five, Theme.clay)
            band(225 + gap, 90 - 2 * gap, false, wk, Theme.sand)
            let s = NSAttributedString(string: text, attributes: [
                .font: Theme.font(text.count > 2 ? 8 : 10, bold: true),
                .foregroundColor: dim ? Theme.stone : (five ?? 100) <= 10 ? Theme.alarm : Theme.ivory])
            let b = s.size(); s.draw(at: NSPoint(x: c.x - b.width / 2, y: c.y - b.height / 2))
            return true
        }
    }
}
