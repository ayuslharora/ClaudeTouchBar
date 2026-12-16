import AppKit

/// The mic button: drives Claude Code's own /voice dictation through its
/// push-to-talk key (Space). Tap to start, tap again to stop, or press Return to stop and send.
/// In hold mode Space is kept "held" with repeat events, like a real key.
/// This app never touches the microphone itself.
final class Voice {
    private(set) var listening = false
    private(set) var notice: String?            // short message for the status text
    private var noticeUntil = Date.distantPast
    private var repeatTimer: Timer?
    private var limit: Timer?
    private var tapMode = false
    private var returnTap: CFMachPort?
    private var sending = false
    /// Claude's terminals, to see when the spoken words have landed.
    var terminals: [String] = []
    /// False while Claude shows a permission prompt, where Return would approve it.
    var maySend: () -> Bool = { true }

    var message: String? {
        if listening { return "Listening… press Return to send" }
        if sending { return "Sending…" }
        return Date() < noticeUntil ? notice : nil
    }

    private func say(_ text: String) { notice = text; noticeUntil = Date().addingTimeInterval(4) }

    /// Claude Code's voice settings: nil when voice is off, else "hold" or "tap".
    private static func mode() -> String? {
        let path = NSHomeDirectory() + "/.claude/settings.json"
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let voice = root["voice"] as? [String: Any]
        let on = (voice?["enabled"] as? Bool) ?? (root["voiceEnabled"] as? Bool) ?? false
        return on ? ((voice?["mode"] as? String) ?? "hold") : nil
    }

    func toggle() {
        if listening { stop(); return }
        guard Keys.hasAccess else { say("Turn on Accessibility first"); Keys.requestAccess(); return }
        guard let mode = Voice.mode() else { say("Type /voice in Claude first"); return }
        guard Detector.frontVSCode() != nil else { return }
        tapMode = mode == "tap"
        listening = true
        catchReturn()
        if tapMode {
            Keys.tap(Keys.space)
        } else {
            Keys.key(Keys.space, down: true)
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
                // Never let a held Space reach another app.
                guard Detector.frontVSCode() != nil else { self?.stop(); return }
                Keys.key(Keys.space, down: true, autorepeat: true)
            }
        }
        limit = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in self?.stop() }
    }

    /// Safe to call at any time.
    func stop() {
        guard listening else { return }
        listening = false
        if let t = returnTap { CFMachPortInvalidate(t); returnTap = nil }
        limit?.invalidate(); limit = nil
        repeatTimer?.invalidate(); repeatTimer = nil
        if tapMode {
            if Detector.frontVSCode() != nil { Keys.tap(Keys.space) }
        } else {
            Keys.key(Keys.space, down: false)
        }
    }

    // MARK: Return while listening

    /// Holds back your Return while the mic is on: the words are not in the prompt yet.
    private func catchReturn() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        returnTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: 1 << CGEventType.keyDown.rawValue,
            callback: { _, type, event, info in
                let pass = Unmanaged.passUnretained(event)
                guard let info else { return pass }
                let voice = Unmanaged<Voice>.fromOpaque(info).takeUnretainedValue()
                if type == .tapDisabledByTimeout, let t = voice.returnTap { CGEvent.tapEnable(tap: t, enable: true); return pass }
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                guard type == .keyDown, voice.listening, !Keys.isOurs(event), code == 36 || code == 76,
                      event.flags.isDisjoint(with: [.maskShift, .maskCommand, .maskControl, .maskAlternate]),
                      Detector.frontVSCode() != nil else { return pass }
                DispatchQueue.main.async { voice.finishAndSend() }
                return nil
            }, userInfo: me)
        guard let t = returnTap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
    }

    private func finishAndSend() {
        guard listening else { return }
        stop()
        sending = true
        waitForWords(since: Date())
    }

    /// Claude needs a moment to turn the last words into text. Send once its screen has
    /// settled: after 1 second at the earliest, 3 at the latest.
    private func waitForWords(since start: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.sending else { return }
            let waited = Date().timeIntervalSince(start)
            let lastOutput = self.terminals.compactMap { path -> Double? in
                var s = stat()
                guard stat(path, &s) == 0 else { return nil }
                return Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9
            }.max() ?? 0
            let settled = Date().timeIntervalSince1970 - lastOutput > 0.4
            guard waited > 3 || (waited > 1 && settled) else { self.waitForWords(since: start); return }
            self.sending = false
            if Detector.frontVSCode() != nil, self.maySend() { Keys.tap(Keys.returnKey) }
        }
    }
}
