import Foundation

// A tiny test runner: swiftc builds this with the sources it tests (see `make test`).
var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

func ev(_ name: String, _ id: String, tty: String?, _ extra: [String: Any] = [:]) -> [String: Any] {
    var e: [String: Any] = ["hook_event_name": name, "session_id": id]
    if let tty { e["ctb_tty"] = tty }
    return e.merging(extra) { _, new in new }
}
func read(_ file: String) -> [String: Any] { ["tool_name": "Read", "tool_input": ["file_path": "/p/\(file)"]] }

// MARK: Model

do {
    let m = Model()
    m.handle(ev("PreToolUse", "s1", tty: "/dev/ttys001", read("a.swift")))
    Thread.sleep(forTimeInterval: 0.01)
    m.handle(ev("PreToolUse", "s2", tty: "/dev/ttys002", read("b.swift")))
    m.place = ["/dev/ttys001"]
    check(m.current?.label == "Reading a.swift", "followsPlace")
}
do {
    let m = Model()
    m.handle(ev("PreToolUse", "s1", tty: "/dev/ttys001", read("a.swift")))
    m.handle(ev("Notification", "s2", tty: "/dev/ttys002", ["notification_type": "permission_prompt"]))
    m.place = ["/dev/ttys001"]
    check(m.current?.state != .permission, "permissionElsewhereIgnored")
}
do {
    let m = Model()
    m.handle(ev("Stop", "s1", tty: "/dev/ttys001"))
    m.handle(ev("Stop", "s2", tty: "/dev/ttys002"))
    m.handle(ev("ReplySuggested", "s2", tty: "/dev/ttys002", ["text": "commit"]))
    m.place = ["/dev/ttys001"]
    let hidden = m.offer == nil
    m.place = ["/dev/ttys002"]
    check(hidden && m.offer?.text == "commit", "offerFollowsPlace")
}
do {
    let m = Model()
    m.handle(ev("PreToolUse", "s3", tty: nil, read("c.swift")))
    m.place = ["/dev/ttys009"]
    check(m.current?.label == "Reading c.swift", "untaggedSessionStillShows")
}
do {
    let m = Model()
    m.handle(ev("PreToolUse", "s1", tty: "/dev/ttys001", read("a.swift")))
    Thread.sleep(forTimeInterval: 0.01)
    m.handle(ev("PreToolUse", "s2", tty: "/dev/ttys002", read("b.swift")))
    m.place = []
    check(m.current?.label == "Reading b.swift", "emptyPlaceMeansAll")
}
do {
    let m = Model()
    m.handle(ev("SessionStart", "s4", tty: "/dev/ttys004", ["source": "startup"]))
    check(m.sessions["s4"]?.tty == "/dev/ttys004", "sessionStartKeepsTTY")
}

exit(failures == 0 ? 0 : 1)
