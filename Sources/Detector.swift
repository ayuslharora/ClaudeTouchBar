import AppKit

/// Decides whether the bar should be up: VS Code is the front app AND a
/// `claude` process is running in one of its integrated terminals.
enum Detector {
    static let vscodeIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]

    static func frontVSCode() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier, vscodeIDs.contains(id) else { return nil }
        return app
    }

    /// The terminals of every `claude` started from a shell somewhere under `vscodePID`.
    /// (A shell parent means the integrated terminal, not the extension panel.)
    static func claudeTerminals(under vscodePID: pid_t) -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,ppid=,tty=,comm="]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        var parent: [Int32: Int32] = [:]
        var name: [Int32: String] = [:]
        var terminal: [Int32: String] = [:]
        var found: [String] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
            parent[pid] = ppid
            terminal[pid] = "/dev/" + f[2]
            name[pid] = (f[3].trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent
        }
        let shells: Set<String> = ["zsh", "bash", "fish", "sh", "-zsh", "-bash"]
        for (pid, n) in name where n == "claude" {
            guard let pp = parent[pid], let pn = name[pp], shells.contains(pn) else { continue }
            var cur = pp
            var hops = 0
            while hops < 40, let up = parent[cur], up > 1 {
                if up == vscodePID { found.append(terminal[pid] ?? ""); break }
                cur = up
                hops += 1
            }
        }
        return found
    }
}
