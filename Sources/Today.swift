import AppKit

/// Claude Today: the time spent with Claude Code on each project since midnight.
/// It reads the time and folder of each line in Claude Code's own logs, never the messages.
final class Today {
    struct Project: Equatable { let name: String, minutes: Int }
    private(set) var projects: [Project] = []
    private(set) var total = 0

    /// A pause longer than this doesn't count.
    private static let pause = 300
    private let root: URL
    private let queue = DispatchQueue(label: "ctb.today", qos: .utility)
    private var busy = false, readAt = Date.distantPast
    // Only touched on `queue`. Each file is read once, then only what was added to it.
    private var day = Date.distantPast
    private var offsets: [String: UInt64] = [:]
    private var stamps: [String: [Int]] = [:]
    private var names: [String: String] = [:]

    init(root: URL = URL(fileURLWithPath: NSHomeDirectory() + "/.claude")) { self.root = root }

    /// Cheap to call often: looks at the logs at most every 30 seconds, away from the main thread.
    func refresh() {
        guard !busy, Date().timeIntervalSince(readAt) > 30 else { return }
        busy = true; readAt = Date()
        queue.async { [self] in
            let found = read(), all = once() / 60
            DispatchQueue.main.async { [self] in
                projects = found; total = all; busy = false
            }
        }
    }

    func read(now: Date = Date()) -> [Project] {
        let midnight = Calendar.current.startOfDay(for: now), fm = FileManager.default
        if midnight != day { day = midnight; offsets = [:]; stamps = [:] }
        let files = fm.enumerator(at: root.appendingPathComponent("projects"), includingPropertiesForKeys: [.contentModificationDateKey])
        while let f = files?.nextObject() as? URL {
            guard f.pathExtension == "jsonl", let at = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  at >= midnight else { continue }
            autoreleasepool { scan(f, since: Int(midnight.timeIntervalSince1970)) }
        }
        return stamps.map { name, all in
            let s = all.sorted()
            return Project(name: name, minutes: zip(s, s.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0 <= Today.pause ? $1.1 - $1.0 : 0) } / 60)
        }.filter { $0.minutes > 0 }.sorted { ($1.minutes, $0.name) < ($0.minutes, $1.name) }
    }

    /// Seconds with Claude at work anywhere. Projects running side by side count once.
    private func once() -> Int {
        let spans = stamps.values.flatMap { all in let s = all.sorted(); return zip(s, s.dropFirst()).filter { $1 - $0 <= Today.pause } }.sorted { $0.0 < $1.0 }
        var sum = 0, reached = 0
        for (from, to) in spans where to > reached { sum += to - max(from, reached); reached = to }
        return sum
    }

    private func scan(_ file: URL, since: Int) {
        guard let h = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? h.close() }
        var from = offsets[file.path] ?? 0
        if let end = try? h.seekToEnd(), end < from { from = 0 }     // rewritten: start over
        guard (try? h.seek(toOffset: from)) != nil else { return }
        let time = Array("\"timestamp\":\"".utf8), cwd = Array("\"cwd\":\"".utf8)
        var rest = Data()
        while let more = try? h.read(upToCount: 4 << 20), !more.isEmpty {
            rest.append(more)
            guard let last = rest.lastIndex(of: 10) else { continue }
            let lines = rest[rest.startIndex...last]
            lines.withUnsafeBytes { raw in
                let base = raw.baseAddress!
                var at = 0
                while at < raw.count {
                    let line = base + at
                    let n = memchr(line, 10, raw.count - at).map { UnsafeRawPointer($0) - line } ?? raw.count - at
                    at += n + 1
                    guard let t = memmem(line, n, time, time.count), let p = memmem(line, n, cwd, cwd.count) else { continue }
                    let digits = UnsafeRawPointer(t) + time.count, path = UnsafeRawPointer(p) + cwd.count
                    guard line + n - digits >= 20, let when = Today.seconds(digits), when >= since,
                          let quote = memchr(path, 34, line + n - path) else { continue }
                    let folder = String(decoding: UnsafeRawBufferPointer(start: path, count: UnsafeRawPointer(quote) - path), as: UTF8.self)
                    if let name = name(folder) { stamps[name, default: []].append(when) }
                }
            }
            from += UInt64(lines.count)
            rest = Data(rest[(last + 1)...])
        }
        offsets[file.path] = from          // a half-written last line is read next time
    }

    /// "2026-12-26T11:09:18" in UTC.
    private static func seconds(_ p: UnsafeRawPointer) -> Int? {
        func num(_ i: Int, _ k: Int) -> Int32 { (i..<i + k).reduce(0) { $0 * 10 + Int32(p.load(fromByteOffset: $1, as: UInt8.self)) - 48 } }
        var t = tm()
        t.tm_year = num(0, 4) - 1900; t.tm_mon = num(5, 2) - 1; t.tm_mday = num(8, 2)
        t.tm_hour = num(11, 2); t.tm_min = num(14, 2); t.tm_sec = num(17, 2)
        let s = timegm(&t)
        return s < 0 ? nil : s
    }

    /// The project a folder belongs to: its git repository, or else the folder up to two levels below home.
    private func name(_ path: String) -> String? {
        if let hit = names[path] { return hit.isEmpty ? nil : hit }
        let home = NSHomeDirectory()
        var out = ""
        if path == home { out = "Home folder" }
        else if !path.hasPrefix("/private/"), !path.hasPrefix("/tmp"), !path.hasPrefix(home + "/.") {
            var at = URL(fileURLWithPath: path), folder: String?
            while at.path.count > 1, at.path != home {
                if FileManager.default.fileExists(atPath: at.path + "/.git") { folder = at.lastPathComponent; break }
                at.deleteLastPathComponent()
            }
            let below = path.hasPrefix(home + "/") ? path.dropFirst(home.count + 1).split(separator: "/").prefix(2).last.map(String.init) : nil
            let words = (folder ?? below ?? (path as NSString).lastPathComponent).replacingOccurrences(of: "-", with: " ")
            out = words.prefix(1).uppercased() + words.dropFirst()
        }
        names[path] = out
        return out.isEmpty ? nil : out
    }

    static func length(_ m: Int) -> String { m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m" }

    /// The total, then the top projects, each over a bar as long as its share of the longest one.
    func picture(width: CGFloat) -> NSImage? {
        guard let top = projects.first else { return nil }
        let shown = Array(projects.prefix(3)), total = total
        return NSImage(size: NSSize(width: width, height: 30), flipped: false) { _ in
            func text(_ s: String, _ size: CGFloat, _ color: NSColor, bold: Bool = false) -> NSAttributedString {
                NSAttributedString(string: s, attributes: [.font: Theme.font(size, bold: bold), .foregroundColor: color])
            }
            let left: CGFloat = 92, gap: CGFloat = 16
            text(Today.length(total), 13, Theme.ivory, bold: true).draw(at: NSPoint(x: 0, y: 13))
            text("today", 10, Theme.stone).draw(at: NSPoint(x: 0, y: 1))
            let step = (width - left + gap) / 3
            for (i, p) in shown.enumerated() {
                let x = left + step * CGFloat(i), w = step - gap
                let time = text(Today.length(p.minutes), 11, Theme.stone), tw = ceil(time.size().width)
                time.draw(at: NSPoint(x: x + w - tw, y: 12))
                let line = NSMutableParagraphStyle(); line.lineBreakMode = .byTruncatingTail
                let name = NSMutableAttributedString(attributedString: text(p.name, 11, Theme.ivory))
                name.addAttribute(.paragraphStyle, value: line, range: NSRange(location: 0, length: name.length))
                name.draw(with: NSRect(x: x, y: 12, width: w - tw - 6, height: ceil(name.size().height)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                func bar(_ width: CGFloat, _ color: NSColor) { color.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: 4, width: width, height: 4), xRadius: 2, yRadius: 2).fill() }
                bar(w, Theme.track)
                bar(max(w * CGFloat(p.minutes) / CGFloat(top.minutes), 4), Theme.clay)
            }
            return true
        }
    }
}
