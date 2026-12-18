import Foundation

/// What Claude Code is doing, built from hook events.
final class Model {
    enum State { case idle, thinking, working, permission, done }

    struct Session {
        var state: State = .idle
        var label = "Ready"
        var detail = ""            // last tool, shown on the permission prompt
        var tools = 0
        var reading = false        // last tool only looks things up
        var lastEvent = Date()
        var lastTool = Date.distantPast
        var log: String?           // Claude Code's own log of the session, for the recap
        var since = Date()         // recaps older than this are out of date
        var recap: String?
        var reply: String?         // what Claude Code suggests you say next
        var tty: String?           // the terminal it runs in, e.g. /dev/ttys003; "" for none, nil from an old relay
    }

    private(set) var sessions: [String: Session] = [:]
    /// The terminals you are using. Only their sessions (and untagged ones) are shown; empty means all.
    var place: Set<String> = []
    /// The one terminal your keys go to, or nil while that isn't certain.
    var front: String?

    /// The sessions that may be shown where you are. A terminal shows only its newest session: one
    /// that crashed never says goodbye, and macOS gives its terminal's name to the next.
    private var visible: [String: Session] {
        guard !place.isEmpty else { return sessions }
        return sessions.filter { _, s in
            guard let tty = s.tty else { return true }
            return place.contains(tty) && !sessions.values.contains { $0.tty == tty && $0.lastEvent > s.lastEvent }
        }
    }

    /// Whether Allow, Always and Reject would reach the session that is asking.
    var canAnswer: Bool {
        guard let front, let s = current else { return false }
        return s.state == .permission && s.tty == front
    }

    /// Whether this session is certainly not the one in front of you.
    func isElsewhere(_ id: String) -> Bool {
        guard let front, let tty = sessions[id]?.tty else { return false }
        return tty != front
    }
    /// The suggested reply is now in that session's prompt box.
    var onReplyTaken: ((String) -> Void)?

    func handle(_ e: [String: Any]) {
        guard let name = e["hook_event_name"] as? String else { return }
        let id = (e["session_id"] as? String) ?? "default"
        var s = sessions[id] ?? Session()
        s.lastEvent = Date()
        if let path = e["transcript_path"] as? String { s.log = path }
        let tty = e["ctb_tty"] as? String
        if let tty { s.tty = tty }
        switch name {
        case "SessionStart":
            s = Session(); s.log = e["transcript_path"] as? String; s.tty = tty
        case "UserPromptSubmit":
            s.state = .thinking; s.label = "Thinking…"; s.tools = 0; s.since = Date(); s.recap = nil; s.reply = nil
        case "PreToolUse":
            let tool = (e["tool_name"] as? String) ?? "tool"
            let input = e["tool_input"] as? [String: Any] ?? [:]
            s.state = .working; s.label = Model.describe(tool, input)
            s.detail = Model.short(tool, input)
            s.reading = ["Read", "Grep", "Glob", "WebFetch", "WebSearch"].contains(tool)
            s.tools += 1
            s.lastTool = Date()
        case "PostToolUse":
            s.state = .thinking        // the label stays: the bar shows the last step a moment longer
            s.lastTool = Date()
        case "Notification":
            let kind = (e["notification_type"] as? String) ?? ""
            let msg = ((e["message"] as? String) ?? "").lowercased()
            if kind == "permission_prompt" || msg.contains("permission") {
                s.state = .permission
            } else if s.state != .working && s.state != .thinking {
                s.state = .idle; s.label = "Ready"
            }
        case "Stop":
            s.state = .done
            s.label = s.tools > 0 ? "Done · \(s.tools) step\(s.tools == 1 ? "" : "s")" : "Done"
        case "ReplySuggested":
            s.reply = (e["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        case "ReplyGone":
            s.reply = nil
        case "ReplyTaken":
            s.reply = nil
            onReplyTaken?(id)
        case "SessionEnd":
            sessions[id] = nil; return
        default:
            return
        }
        sessions[id] = s
    }

    /// While Claude is waiting, looks for a recap of the session on show.
    func lookForRecap() {
        guard let (id, s) = visible.max(by: { $0.value.lastEvent < $1.value.lastEvent }),
              s.state == .idle || s.state == .done, let log = s.log else { return }
        Recap.find(in: log, after: s.since) { [weak self] text in
            guard let self, let now = self.sessions[id], now.since == s.since else { return }
            self.sessions[id]?.recap = text
        }
    }

    /// The reply on offer, once Claude has finished and is waiting for you.
    var offer: (session: String, text: String)? {
        guard let (id, s) = visible.max(by: { $0.value.lastEvent < $1.value.lastEvent }),
              s.state == .idle || s.state == .done, let text = s.reply else { return nil }
        return (id, text)
    }

    /// The session the bar should show: one that needs you, else the most recent.
    var current: Session? {
        let all = visible.values
        if let p = all.first(where: { $0.state == .permission }) { return p }
        return all.max(by: { $0.lastEvent < $1.lastEvent })
    }

    // MARK: wording (file *names* only, never contents)

    static func describe(_ tool: String, _ input: [String: Any]) -> String {
        let file = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent }
        switch tool {
        case "Read": return "Reading \(file ?? "a file")"
        case "Edit", "MultiEdit", "NotebookEdit": return "Editing \(file ?? "a file")"
        case "Write": return "Writing \(file ?? "a file")"
        case "Bash":
            return "Running \(program(input) ?? "a command")"
        case "Grep", "Glob": return "Searching the project"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Task", "Agent": return "Asking a helper agent"
        default: return "Using \(tool)"
        }
    }

    /// The program a shell command runs, e.g. "git". Leading VAR=value settings may
    /// hold secrets, so they are never shown; anything unclear gives nil.
    static func program(_ input: [String: Any]) -> String? {
        guard let command = input["command"] as? String else { return nil }
        func matches(_ t: String, _ re: String) -> Bool { t.range(of: re, options: .regularExpression) != nil }
        var words = command.components(separatedBy: CharacterSet(charactersIn: " \t\n;&|")).filter { !$0.isEmpty }[...]
        while let w = words.first {
            if matches(w, "^[A-Za-z_][A-Za-z0-9_]*\\+?=") {
                guard matches(w, "^[^\"'`$(\\\\]*$") else { return nil }
                words.removeFirst()
            } else if w == "cd" { words = words.dropFirst(2) } else { break }
        }
        guard let w = words.first, matches(w, "^[A-Za-z0-9._/~-]+$") else { return nil }
        if ["for", "while", "until", "if", "case", "function", "then", "do"].contains(w) { return nil }   // a script
        let name = (w as NSString).lastPathComponent
        return name.count <= 24 ? name : nil
    }

    static func short(_ tool: String, _ input: [String: Any]) -> String {
        if let f = input["file_path"] as? String { return "\(tool) · \((f as NSString).lastPathComponent)" }
        if tool == "Bash" { return "Run · \(program(input) ?? "a command")" }
        return tool
    }
}
