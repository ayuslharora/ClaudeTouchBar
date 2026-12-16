import AppKit

/// Mascot art, loaded from ~/.claudetouchbar/mascot/.
///
/// Each subfolder is one version of the mascot, and versions only ever add up:
/// every version that has art for the current mood takes a 15-second turn. While Claude
/// works, the first version (the chef) takes three turns for each one of the others.
/// Files are named after a mood (idle, thinking, reading, working, alert, done,
/// sleepy), numbered for animation at 8 frames a second: idle-1.png, idle-2.png...
/// A single still (idle.png) is bounced by the app. PNGs placed directly in the
/// mascot folder count as one more version. With no art at all, the bar
/// shows text only.
enum Custom {
    /// 22x12 art lands on whole pixels here (2.5pt = 5 device pixels each).
    static let canvas = NSSize(width: 55, height: 30)
    static let dir = NSHomeDirectory() + "/.claudetouchbar/mascot"
    private static let turn: TimeInterval = 15

    private static var cache: [String: [[NSImage]]] = [:]      // mood -> versions -> frames
    private static var folders: [String] = []
    private static var stamp: [Date] = []
    private static var checkedAt = Date.distantPast

    private static func load(_ folder: String, _ mood: String) -> [NSImage] {
        var out: [NSImage] = []
        while let img = NSImage(contentsOfFile: "\(folder)/\(mood)-\(out.count + 1).png") { out.append(img) }
        if out.isEmpty, let img = NSImage(contentsOfFile: "\(folder)/\(mood).png") { out = [img] }
        return out
    }

    private static func versions(_ mood: String) -> [[NSImage]] {
        if let hit = cache[mood] { return hit }
        let found = folders.map { load($0, mood) }.filter { !$0.isEmpty }
        cache[mood] = found
        return found
    }

    /// Picks up added or changed folders within a few seconds, without a restart.
    private static func refreshFolders() {
        guard Date().timeIntervalSince(checkedAt) > 5 else { return }
        checkedAt = Date()
        let fm = FileManager.default
        let subs = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted().map { "\(dir)/\($0)" }.filter {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue
        }
        let all = subs + [dir]
        let now = all.map { ((try? fm.attributesOfItem(atPath: $0))?[.modificationDate] as? Date) ?? .distantPast }
        if all != folders || now != stamp { folders = all; stamp = now; cache.removeAll() }
    }

    static func image(mood: Mood, tick t: Int, lift: Int) -> NSImage? {
        refreshFolders()
        var sets = versions("\(mood)")
        if sets.isEmpty && mood == .reading { sets = versions("working") }
        if sets.isEmpty { sets = versions("idle") }
        guard !sets.isEmpty else { return nil }
        if mood == .working, sets.count > 1 { sets = [sets[0], sets[0], sets[0]] + sets[1...] }   // the chef's favourite
        let set = sets[Int(Date().timeIntervalSinceReferenceDate / turn) % sets.count]
        let frame = set[t % set.count]
        let still = set.count == 1
        return NSImage(size: canvas, flipped: false) { rect in
            let box = NSSize(width: rect.width, height: rect.height - (still ? 4 : 0))
            let s = frame.size
            let k = min(box.width / s.width, box.height / s.height)
            NSGraphicsContext.current?.imageInterpolation = s.width <= 64 ? .none : .high
            frame.draw(in: NSRect(x: 0, y: still ? CGFloat(lift) * 2 : 0, width: s.width * k, height: s.height * k))
            return true
        }
    }
}
