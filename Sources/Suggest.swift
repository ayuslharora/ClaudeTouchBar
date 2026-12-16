import AppKit
import Carbon.HIToolbox

/// The line being typed to Claude, as far as this app knows it. Memory only.
struct TypedLine {
    private(set) var text = ""

    /// Follows one key press. Anything that moves the cursor or ends the line forgets it.
    mutating func press(code: Int, characters: String, flags: NSEvent.ModifierFlags) {
        let mods = flags.intersection([.command, .control, .option])
        switch code {
        case kVK_Delete where mods.isEmpty:
            if !text.isEmpty { text.removeLast() }
        case _ where !mods.isEmpty, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape, kVK_Tab, kVK_Delete, kVK_ForwardDelete,
             kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown:
            text = ""
        default:
            let plain = characters.unicodeScalars.allSatisfy { $0.value >= 32 && !(0xF700...0xF8FF).contains($0.value) }
            if plain { text = String((text + characters).suffix(200)) } else { text = "" }
        }
    }

    mutating func forget() { text = "" }
    mutating func replaceEnd(_ count: Int, with word: String) { text = String((text.dropLast(count) + word).suffix(200)) }

    /// The unfinished word at the end ("" after a space).
    var partial: String { String(text.reversed().prefix { !$0.isWhitespace }.reversed()) }

    /// Plain writing only: not commands, shell lines, file mentions, paths, numbers or code.
    var wantsWords: Bool {
        guard let first = text.first(where: { !$0.isWhitespace }), first != "/", first != "!" else { return false }
        return partial.allSatisfy { $0.isLetter || $0 == "'" || $0 == "’" }
    }
}

/// Word suggestions while you type to Claude, from the same macOS engine other apps use.
/// A key counts only if Claude's own terminal received it at that moment, so typing in the
/// editor or in any other terminal is ignored and never kept.
final class Suggest {
    private(set) var words: [String] = []
    /// Terminals Claude is running in, e.g. /dev/ttys003.
    var terminals: [String] = []

    private var line = TypedLine()
    private var monitors: [Any] = []
    private var ticket = 0
    private var lastKey = Date.distantPast
    /// Off while you speak: the mic is on, or you are holding Space to talk.
    var micOn = false { didSet { if micOn != oldValue { reset() } } }
    private var spokeAt = Date.distantPast
    private var speaking: Bool { micOn || Date().timeIntervalSince(spokeAt) < 1.5 }
    private let tag = NSSpellChecker.uniqueSpellDocumentTag()

    private var enabled: Bool { UserDefaults.standard.object(forKey: "suggestions") as? Bool ?? true }

    func start() {
        guard monitors.isEmpty, enabled, Keys.hasAccess else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] in self?.key($0) }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.reset() }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        reset()
    }

    func reset() { ticket += 1; line.forget(); words = [] }

    /// Suggestions step aside 3 seconds after you stop typing.
    func tidy() { if !words.isEmpty, Date().timeIntervalSince(lastKey) > 3 { words = [] } }

    private func key(_ e: NSEvent) {
        guard e.cgEvent.map(Keys.isOurs) != true, !IsSecureEventInputEnabled() else { return }
        // A held Space is Claude Code's push-to-talk, not writing.
        if e.isARepeat, Int(e.keyCode) == kVK_Space { spokeAt = Date() }
        guard !speaking else { reset(); return }
        let pressed = Date().timeIntervalSince1970
        let code = Int(e.keyCode), characters = e.characters ?? "", flags = e.modifierFlags
        confirm(since: pressed - 0.03, until: pressed + 0.15) { [weak self] reachedClaude in
            guard let self else { return }
            guard reachedClaude else { self.reset(); return }
            self.lastKey = Date()
            self.line.press(code: code, characters: characters, flags: flags)
            self.ask()
        }
    }

    /// True once one of Claude's terminals has read a key since the given time.
    private func confirm(since: Double, until: Double, done: @escaping (Bool) -> Void) {
        let hit = terminals.contains { path in
            var s = stat()
            guard stat(path, &s) == 0 else { return false }
            return Double(s.st_atimespec.tv_sec) + Double(s.st_atimespec.tv_nsec) / 1e9 >= since
        }
        if hit || Date().timeIntervalSince1970 > until { done(hit); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.confirm(since: since, until: until, done: done) }
    }

    private func ask() {
        ticket += 1
        guard line.wantsWords else { words = []; return }
        let mine = ticket, text = line.text, partial = line.partial
        NSSpellChecker.shared.requestCandidates(
            forSelectedRange: NSRange(location: (text as NSString).length, length: 0), in: text,
            types: NSTextCheckingAllTypes, options: nil, inSpellDocumentWithTag: tag) { [weak self] _, results in
                let found = Suggest.choose(results.compactMap(\.replacementString), partial: partial)
                DispatchQueue.main.async {
                    guard let self, mine == self.ticket, !self.speaking else { return }      // something newer was typed
                    self.words = found
                }
            }
    }

    /// The best three real words, leaving out the one already typed.
    static func choose(_ options: [String], partial: String) -> [String] {
        var out: [String] = []
        for o in options.map({ $0.trimmingCharacters(in: .whitespaces) }) {
            guard !o.isEmpty, o != partial, !out.contains(o), o.count <= 18,
                  o.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "’" || $0 == "-" || $0 == " " }) else { continue }
            out.append(o)
            if out.count == 3 { break }
        }
        return out
    }

    /// Finishes or replaces the word being typed, adds a space, then suggests the next one.
    func accept(_ index: Int) {
        guard words.indices.contains(index), Detector.frontVSCode() != nil else { return }
        let word = words[index], partial = line.partial
        if word.hasPrefix(partial) {
            Keys.type(String(word.dropFirst(partial.count)) + " ")
        } else {
            for _ in partial { Keys.tap(Keys.delete) }
            Keys.type(word + " ")
        }
        line.replaceEnd(partial.count, with: word + " ")
        words = []
        lastKey = Date()
        ask()
    }

    /// For trying the look without typing.
    func preview(_ text: String) { line.forget(); line.replaceEnd(0, with: text); lastKey = Date(); ask() }
}
