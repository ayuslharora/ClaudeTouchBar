import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private lazy var bar = Bar(model: model)
    private let hooks = HookServer()
    private var tick = 0
    private var shown = false
    private let queue = DispatchQueue(label: "detector")
    private var checking = false
    private var checkAgain = false          // asked to check while a check was running
    private var focusedShell: pid_t?        // the active VS Code terminal, from the VS Code extension
    private var checkedHost: pid_t?         // the app in front at the last check

    func applicationDidFinishLaunching(_ note: Notification) {
        guard Presenter.isAvailable else {
            NSLog("ClaudeTouchBar: system-modal Touch Bar API unavailable on this macOS")
            NSApp.terminate(nil); return
        }
        Keys.requestAccess()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        hooks.onEvent = { [weak self] e in
            if (e["hook_event_name"] as? String) == "CTBRevealClose" { self?.revealClose(); return }
            if (e["hook_event_name"] as? String) == "CTBShowLimits" { self?.bar.showLimitDetails(); return }
            if (e["hook_event_name"] as? String) == "CTBFocus" {
                guard let self, let pid = (e["pid"] as? NSNumber)?.int32Value else { return }
                if pid != self.focusedShell { self.model.front = nil }      // no buttons until it's looked up
                self.focusedShell = pid
                self.evaluate()
                return
            }
            if (e["hook_event_name"] as? String) == "CTBSuggest", let t = e["text"] as? String { self?.bar.suggest.preview(t); return }
            self?.model.handle(e)
        }
        try? "accessibility=\(Keys.hasAccess)\n".write(toFile: HookServer.dir + "/status.txt", atomically: true, encoding: .utf8)
        bar.onSwipeRight = { [weak self] in self?.revealClose() }
        if !hooks.start() { NSLog("ClaudeTouchBar: could not open hook socket") }
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.evaluate() }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.shown else { return }
            self.model.lookForRecap()
        }
        Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { [weak self] _ in
            guard let self, self.shown else { return }
            self.tick += 1
            self.bar.refresh(tick: self.tick)
        }
        evaluate()
        Connect.refresh()
        DispatchQueue.main.async { Connect.offer() }
    }

    @objc private func frontChanged() { evaluate() }

    /// Show the bar only while VS Code or Terminal is in front and Claude runs in it.
    private func evaluate() {
        guard let host = Detector.frontHost() else { setShown(false); return }
        if host.processIdentifier != checkedHost { checkedHost = host.processIdentifier; model.front = nil }
        guard !checking else { checkAgain = true; return }
        checking = true
        let focusedShell = focusedShell
        queue.async { [weak self] in
            let (terminals, front) = Detector.scan(host: host, focusedShell: focusedShell)
            DispatchQueue.main.async {
                guard let self else { return }
                self.checking = false
                defer { if self.checkAgain { self.checkAgain = false; self.evaluate() } }
                // Re-check that the same app is still in front after the async work.
                let stillFront = Detector.frontHost()?.processIdentifier == host.processIdentifier
                Detector.ready = terminals
                self.bar.suggest.terminals = terminals
                self.bar.voice.terminals = terminals
                self.setShown(!terminals.isEmpty && stillFront)
                // You may have moved on while this check ran. Then the next one decides.
                self.model.front = stillFront && self.focusedShell == focusedShell ? front : nil
                let place = Set(front.map { [$0] } ?? terminals)
                if place != self.model.place {
                    // You moved to another terminal: show its session now, not at the next tick.
                    self.model.place = place
                    self.model.lookForRecap()
                    if self.shown { self.bar.refresh(tick: self.tick) }
                }
                if self.shown { self.bar.suggest.start() }       // also picks up a permission given later
            }
        }
    }

    /// Swipe left-to-right: show the close "X" for a few seconds, then hide it again.
    private var hideWork: DispatchWorkItem?
    private func revealClose() {
        guard shown else { return }
        bar.closeVisible = true
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.bar.closeVisible = false }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    private func setShown(_ on: Bool) {
        guard on != shown else { return }
        shown = on
        if !on { bar.suggest.stop(); bar.voice.stop() }      // never leave Space held down
        if on { Presenter.present(bar.touchBar) } else { Presenter.dismiss(bar.touchBar) }
    }

    func applicationWillTerminate(_ note: Notification) {
        bar.voice.stop()
        if shown { Presenter.dismiss(bar.touchBar) }
        hooks.stop()
    }
}

if Connect.fromCommandLine() { exit(0) }
// A second copy (from Homebrew, say) would take over the first one's socket.
let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
if others.contains(where: { $0.processIdentifier != getpid() }) { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
