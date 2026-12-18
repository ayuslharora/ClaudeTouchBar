import AppKit

/// Decides whether the bar should be up: VS Code is the front app and `claude` is running in
/// one of its integrated terminals, or Terminal is and `claude` is running in the selected tab.
enum Detector {
    private static let terminalID = "com.apple.Terminal"
    private static let hostIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", terminalID]

    /// Where Claude can be typed to right now, as of the last check. Main thread only.
    static var ready: [String] = []

    /// The front app, if it is one that Claude can run in.
    static func frontHost() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier, hostIDs.contains(id) else { return nil }
        return app
    }

    /// Asked right before pressing a key for you. Terminal's tab is looked up again, because
    /// you may have switched since the last check.
    static func mayPress() -> Bool {
        guard let host = frontHost() else { return false }
        guard host.bundleIdentifier == terminalID else { return true }
        guard let tab = selectedTab(of: host.processIdentifier, timeout: 0.3) else { return false }
        return ready.contains(tab)
    }

    /// `tty of selected tab of window 1`, asked of Terminal. The first time, macOS asks you to
    /// allow it. Nil when you said no, or when the front window has no tabs, like Settings.
    private static func selectedTab(of pid: pid_t, timeout: TimeInterval) -> String? {
        func specifier(_ want: String, form: String, _ data: NSAppleEventDescriptor, of parent: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
            let r = NSAppleEventDescriptor.record()
            r.setDescriptor(.init(typeCode: code(want)), forKeyword: code("want"))
            r.setDescriptor(.init(enumCode: code(form)), forKeyword: code("form"))
            r.setDescriptor(data, forKeyword: code("seld"))
            r.setDescriptor(parent, forKeyword: code("from"))
            return r.coerce(toDescriptorType: code("obj "))
        }
        guard let window = specifier("cwin", form: "indx", .init(int32: 1), of: .null()),
              let tab = specifier("prop", form: "prop", .init(typeCode: code("tcnt")), of: window),
              let tty = specifier("prop", form: "prop", .init(typeCode: code("ttty")), of: tab) else { return nil }
        let get = NSAppleEventDescriptor(eventClass: code("core"), eventID: code("getd"), targetDescriptor: .init(processIdentifier: pid),
                                         returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        get.setParam(tty, forKeyword: code("----"))
        let reply = try? get.sendEvent(options: .waitForReply, timeout: timeout)
        return reply?.paramDescriptor(forKeyword: code("----"))?.stringValue
    }

    private static func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    /// One snapshot of `ps -axo pid=,ppid=,tty=,comm=`.
    struct Processes {
        var parent: [Int32: Int32] = [:]
        var name: [Int32: String] = [:]
        var terminal: [Int32: String] = [:]

        init(ps: String) {
            for line in ps.split(separator: "\n") {
                let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard f.count == 4, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
                parent[pid] = ppid
                terminal[pid] = "/dev/" + f[2]
                name[pid] = (f[3].trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent
            }
        }

        static func now() -> Processes {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/ps")
            p.arguments = ["-axo", "pid=,ppid=,tty=,comm="]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return Processes(ps: "") }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return Processes(ps: String(decoding: data, as: UTF8.self))
        }
    }

    private static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "-zsh", "-bash"]

    /// The terminals of every `claude` started from a shell somewhere under `hostPID`.
    /// (A shell parent means a terminal, not VS Code's extension panel.)
    static func claudeTerminals(under hostPID: pid_t, in p: Processes) -> [String] {
        var found: [String] = []
        for (pid, n) in p.name where n == "claude" {
            guard let pp = p.parent[pid], let pn = p.name[pp], shells.contains(pn) else { continue }
            var cur = pp
            var hops = 0
            while hops < 40, let up = p.parent[cur], up > 1 {
                if up == hostPID { found.append(p.terminal[pid] ?? ""); break }
                cur = up
                hops += 1
            }
        }
        return found
    }

    /// The terminal of the `claude` running in this shell (VS Code reports the shell), if any.
    static func claudeTerminal(inShell shell: pid_t, in p: Processes) -> String? {
        if p.name[shell] == "claude" { return p.terminal[shell] }
        return p.name.first { $0.value == "claude" && p.parent[$0.key] == shell }.flatMap { p.terminal[$0.key] }
    }

    /// Where you are: the focused terminal if Claude runs there, otherwise every Claude terminal.
    static func place(ready: [String], focused: String?) -> [String] {
        guard let focused, ready.contains(focused) else { return ready }
        return [focused]
    }

    /// One look at the front app: where Claude can be typed to, and the terminals to show.
    /// `focusedShell` is the active VS Code terminal's shell, as the VS Code extension reported it.
    static func scan(host: NSRunningApplication, focusedShell: pid_t?) -> (ready: [String], place: [String]) {
        let p = Processes.now()
        let found = claudeTerminals(under: host.processIdentifier, in: p)
        if host.bundleIdentifier == terminalID {
            guard !found.isEmpty, let tab = selectedTab(of: host.processIdentifier, timeout: 2) else { return ([], []) }
            let ready = found.filter { $0 == tab }
            return (ready, ready)
        }
        return (found, place(ready: found, focused: focusedShell.flatMap { claudeTerminal(inShell: $0, in: p) }))
    }
}
