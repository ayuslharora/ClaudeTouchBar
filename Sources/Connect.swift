import AppKit
import JavaScriptCore

/// Connects the app to Claude Code: hooks in ~/.claude/settings.json, the scripts and mascots in
/// ~/.claudetouchbar and the reply add-on. Asks first, once. `--connect` and `--disconnect` do it by hand.
enum Connect {
    private static let home = NSHomeDirectory()
    private static let settings = home + "/.claude/settings.json"
    private static let relay = HookServer.dir + "/relay.sh", limits = HookServer.dir + "/limits.sh"
    private static let fm = FileManager.default

    struct Failure: Error { let text: String }

    static var isConnected: Bool {
        guard let d = fm.contents(atPath: settings), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let hooks = o["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { groups in
            (groups as? [[String: Any]] ?? []).contains { g in
                (g["hooks"] as? [[String: Any]] ?? []).contains { $0["command"] as? String == relay }
            }
        }
    }

    // MARK: Files

    private static func bundled(_ name: String) -> String { Bundle.main.resourcePath! + "/" + name }

    private static func put(_ name: String, at path: String) throws {
        guard fm.fileExists(atPath: bundled(name)) else { throw Failure(text: "\(name) is missing from the app.") }
        if fm.contentsEqual(atPath: bundled(name), andPath: path) { return }
        let new = path + ".new"
        try? fm.removeItem(atPath: new)
        try fm.copyItem(atPath: bundled(name), toPath: new)
        try? fm.removeItem(atPath: path)
        try fm.moveItem(atPath: new, toPath: path)
    }

    private static func putFiles() throws {
        try fm.createDirectory(atPath: HookServer.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try put("relay.sh", at: relay)
        try put("limits.sh", at: limits)
        if !fm.fileExists(atPath: Custom.dir) { try put("mascot", at: Custom.dir) }      // yours, once it is there
    }

    /// After an update: the scripts you already agreed to, in this version's form.
    static func refresh() {
        guard isConnected else { return }
        do {
            try putFiles()
            if fm.fileExists(atPath: HookServer.dir + "/mod") { try put("mod", at: HookServer.dir + "/mod") }
        } catch { NSLog("ClaudeTouchBar: could not refresh its files: \(error)") }
    }

    // MARK: Claude Code's settings

    /// JavaScript keeps your settings in the order you wrote them; Foundation's JSON would shuffle them.
    private static let edit = """
    function edit(text, relay, limits, connect) {
      const data = text === null ? {} : JSON.parse(text);
      if (data === null || typeof data !== 'object' || Array.isArray(data)) throw new Error('not a settings object');
      const read = 'input=$(cat);', tap = ` printf '%s' "$input" | ${limits};`;
      const hooks = data.hooks || {};
      for (const ev of Object.keys(hooks)) {                       // drop our own entries only
        hooks[ev] = hooks[ev].map(g => {
          const rest = (g.hooks || []).filter(h => h.command !== relay);
          return rest.length === (g.hooks || []).length ? g : (rest.length ? {...g, hooks: rest} : null);
        }).filter(g => g !== null);
        if (!hooks[ev].length) delete hooks[ev];
      }
      const line = data.statusLine;
      const canTap = line && typeof line === 'object' && typeof line.command === 'string';
      if (canTap) line.command = line.command.split(tap).join('');
      if (connect) {
        if (canTap && line.command.startsWith(read)) line.command = read + tap + line.command.slice(read.length);
        for (const ev of ['SessionStart', 'UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'Notification', 'Stop', 'SessionEnd'])
          (hooks[ev] = hooks[ev] || []).push({hooks: [{type: 'command', command: relay, timeout: 5}]});
      }
      if (Object.keys(hooks).length) data.hooks = hooks; else delete data.hooks;
      return JSON.stringify(data, null, 2) + '\\n';
    }
    """

    static func edited(_ text: String?, connect: Bool) throws -> String {
        let js = JSContext()!
        js.evaluateScript(edit)
        let out = js.objectForKeyedSubscript("edit").call(withArguments: [text ?? NSNull(), relay, limits, connect])
        if let e = js.exception { throw Failure(text: "~/.claude/settings.json couldn't be read, so nothing in it was changed (\(e)).") }
        guard let s = out?.toString() else { throw Failure(text: "~/.claude/settings.json couldn't be changed.") }
        return s
    }

    private static func editSettings(connect: Bool) throws {
        let file = URL(fileURLWithPath: settings).resolvingSymlinksInPath()     // keep a linked dotfile linked
        let old = fm.fileExists(atPath: file.path) ? try String(contentsOf: file, encoding: .utf8) : nil
        if old == nil && !connect { return }
        let new = try edited(old, connect: connect)
        guard new != old else { return }
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var mode: Any = 0o600
        if old != nil {
            mode = (try fm.attributesOfItem(atPath: file.path))[.posixPermissions] ?? mode
            var backup = settings + ".ctb-backup-\(Int(Date().timeIntervalSince1970))", n = 1
            while fm.fileExists(atPath: backup) { n += 1; backup = settings + ".ctb-backup-\(Int(Date().timeIntervalSince1970))-\(n)" }
            try fm.copyItem(atPath: file.path, toPath: backup)
        }
        try new.write(to: file, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }

    // MARK: The reply add-on

    private static func claude(_ args: [String]) -> Bool {
        guard let path = ClaudeFinder.path() else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home; env["PATH"] = ClaudeFinder.searchPath(for: path)
        p.environment = env
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Returns what didn't work, if anything. The bar works without the add-on.
    static func connect() throws -> String? {
        try putFiles()
        try editSettings(connect: true)
        let mod = HookServer.dir + "/mod"
        try put("mod", at: mod)
        _ = claude(["plugin", "marketplace", "add", mod])          // fails when it is already there
        return claude(["plugin", "install", "touchbar-reply@claudetouchbar"]) ? nil
            : "Suggested replies couldn't be added. Everything else works. To try again, install or update Claude Code, then run this in Terminal:\n\nclaude plugin marketplace add ~/.claudetouchbar/mod\nclaude plugin install touchbar-reply@claudetouchbar"
    }

    static func disconnect() throws {
        try editSettings(connect: false)
        _ = claude(["plugin", "uninstall", "touchbar-reply@claudetouchbar"])
        _ = claude(["plugin", "marketplace", "remove", "claudetouchbar"])
    }

    // MARK: Asking

    private static func say(_ title: String, _ text: String, _ buttons: [String]) -> Bool {
        let a = NSAlert()
        a.messageText = title; a.informativeText = text
        buttons.forEach { a.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }

    static func offer() {
        let key = "askedToConnect"
        guard !isConnected, !UserDefaults.standard.bool(forKey: key) else { return }
        let yes = say("Connect Claude Touch Bar to Claude Code?",
                      "It adds a small script to seven of Claude Code's events, a step to your status line if it can, and an add-on for suggested replies. Your current settings are backed up first, next to ~/.claude/settings.json.\n\nEverything stays on this Mac. Without this, the Touch Bar can't show what Claude is doing.",
                      ["Connect", "Not Now"])
        UserDefaults.standard.set(true, forKey: key)
        guard yes else { return }
        DispatchQueue.global().async {
            let result: (String, String)
            do {
                let missing = try connect()
                result = ("Connected", (missing.map { $0 + "\n\n" } ?? "") + "Start a new Claude session in Terminal or VS Code to see it on the Touch Bar. Allow Claude Touch Bar in System Settings > Privacy & Security > Accessibility so its buttons work.")
            } catch { result = ("Couldn't connect", (error as? Failure)?.text ?? error.localizedDescription) }
            DispatchQueue.main.async { _ = say(result.0, result.1, ["OK"]) }
        }
    }

    /// `--connect` or `--disconnect` in Terminal. True when there was one.
    static func fromCommandLine() -> Bool {
        let on = CommandLine.arguments.contains("--connect")
        guard on || CommandLine.arguments.contains("--disconnect") else { return false }
        do {
            if on { print(try connect() ?? "Connected. Start a new Claude session.") } else { try disconnect(); print("Disconnected.") }
        } catch { print((error as? Failure)?.text ?? error.localizedDescription); exit(1) }
        return true
    }
}
