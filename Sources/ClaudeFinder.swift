import Foundation

/// Where Claude Code is installed: its own installer, Homebrew, npm and others all differ.
enum ClaudeFinder {
    private static var found: String?

    static func path() -> String? {
        if let f = found, usable(f) { return f }
        found = candidates(home: NSHomeDirectory()).first(where: usable) ?? askShell()
        return found
    }

    /// npm's claude is a script that needs `node`, which sits next to it.
    static func searchPath(for claude: String) -> String {
        let own = (claude as NSString).deletingLastPathComponent
        return ([own, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"] as [String]).joined(separator: ":")
    }

    static func candidates(home: String) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin",
         "\(home)/.bun/bin", "\(home)/.volta/bin"].map { $0 + "/claude" }
    }

    private static func usable(_ p: String) -> Bool { FileManager.default.isExecutableFile(atPath: p) }

    /// Anywhere else (nvm, say), your login shell knows. Gives up after 5 seconds.
    private static func askShell() -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        p.arguments = ["-lic", "command -v claude"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if p.isRunning { p.terminate() } }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return text.split(separator: "\n").map(String.init).last { $0.hasPrefix("/") && usable($0) }
    }
}
