# Follow the Terminal Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Touch Bar shows the Claude session in the terminal you are using, and in VS Code (with an optional extension) switches the moment you change terminal tab.

**Architecture:** `relay.sh` tags every hook event with its terminal (`ctb_tty`). `Model` keeps a tty per session and only considers sessions in `place`, a set of ttys that `AppDelegate` sets from `Detector`: Terminal's selected tab, the VS Code terminal the extension last reported, or every Claude terminal in the front app as a fallback. The optional VS Code extension sends `CTBFocus` with the active terminal's shell pid over the existing socket.

**Tech Stack:** Swift 6.2 (swiftc, Command Line Tools only, no XCTest), POSIX sh, plain JavaScript VS Code extension (no npm dependencies), Node 25 for its test.

**Spec:** `docs/superpowers/specs/2026-12-18-follow-the-terminal-design.md`

## Global Constraints

- No extra polling: Terminal's selected tab is still checked by the existing 1-second `evaluate()` timer only.
- Nothing leaves the Mac; the extension only writes to `~/.claudetouchbar/sock`.
- `relay.sh` must never block Claude and must always `exit 0`.
- Sessions with no `ctb_tty` (from an old relay) still count everywhere.
- Allow / Always / Reject only ever appear for a session in `place`.
- No new dependencies: the extension uses only `vscode`, `net`, `os`, `path`; packing uses `zip`.
- Commits: on branch `follow-terminal`, no Claude/Anthropic attribution lines of any kind.

## Review Focus

- A `CTBFocus` arriving while `evaluate()` is already running must not be dropped. The bar must still switch (Task 4, manual check step).
- When the active VS Code terminal has no Claude in it, the bar must show the most recent VS Code session, not disappear (Task 3 test `fallsBackWhenFocusedHasNoClaude`).
- A session started before the new relay was installed must keep showing (Task 2 test `untaggedSessionStillShows`).
- A permission prompt in another terminal must never put Allow / Reject on the bar (Task 2 test `permissionElsewhereIgnored`).
- An unfocused VS Code window must not send anything, or the window in the background would steal the bar (Task 5 test `unfocusedWindowSendsNothing`).

---

### Task 1: relay.sh tags events with their terminal

**Files:**
- Modify: `scripts/relay.sh`
- Create: `tests/relay_test.sh`
- Modify: `Makefile` (add `test` target running `sh tests/relay_test.sh`; Task 2 extends it)

**Interfaces:**
- Produces: every event that reaches the socket has `"ctb_tty":"/dev/ttysNNN"` as its first key when a tty was found, otherwise it is passed through byte for byte.

- [ ] **Step 1: Write `tests/relay_test.sh`.** It uses a temp `HOME`, listens with `nc -lU "$HOME/.claudetouchbar/sock" > out &`, pipes `{"hook_event_name":"Stop","session_id":"s1"}` into `scripts/relay.sh`, and checks:
  - `out` parses with `python3 -c 'import json,sys; json.load(sys.stdin)'` and still has `session_id == "s1"`.
  - If `ps -o tty= -p $PPID` of the test shell's ancestors has a tty, `ctb_tty` starts with `/dev/tty`. If not (as in CI), `out` equals the input exactly.
  - `relayIsQuickWithoutSocket`: with no socket, relay exits 0 in under 2 s.
  - `nonObjectPassesThrough`: input `[]` reaches the socket unchanged.
- [ ] **Step 2: Run `sh tests/relay_test.sh`.** Expected: FAIL, because `ctb_tty` is missing.
- [ ] **Step 3: Change `relay.sh`.** Read stdin once into `EVENT` (`cat`). Find the tty by walking up from `$PPID` for at most 6 hops with `ps -o tty=,ppid= -p`, taking the first value that isn't `??`. If one is found and `EVENT` starts with `{`, set `EVENT="{\"ctb_tty\":\"/dev/$t\",${EVENT#\{}"`. Send it with `printf '%s' "$EVENT" | nc -U -w1`. The SessionStart fallback then reads `$EVENT` instead of stdin.
- [ ] **Step 4: Run `sh tests/relay_test.sh`.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "Tag each hook event with the terminal it came from"`

### Task 2: Model shows only sessions in the current place

**Files:**
- Modify: `Sources/Model.swift`
- Create: `tests/main.swift`
- Modify: `Makefile`. `test:` also runs `swiftc -o build/tests Sources/Model.swift Sources/Recap.swift Sources/Theme.swift tests/main.swift && build/tests`.

**Interfaces:**
- Consumes: `ctb_tty` from Task 1.
- Produces: `Model.Session.tty: String?`, `Model.place: Set<String>` (empty means every session), and `current`, `offer` and `lookForRecap()` restricted to sessions whose `tty` is nil or in `place`.

- [ ] **Step 1: Write `tests/main.swift`.** It uses a tiny `check(_ ok: Bool, _ name: String)` that prints FAIL and sets `exit(1)`. Helper: `ev(_ name: String, _ id: String, tty: String?, extra: [String: Any] = [:])` builds an event. Tests:
  - `followsPlace`: s1 on ttys001 does `PreToolUse` Read `a.swift`, then s2 on ttys002 does Read `b.swift`. With `place = ["/dev/ttys001"]`, `current?.label == "Reading a.swift"`.
  - `permissionElsewhereIgnored`: s2 on ttys002 gets `Notification` with `notification_type` `permission_prompt`. With `place = ["/dev/ttys001"]`, `current?.state != .permission`.
  - `offerFollowsPlace`: s2 gets `Stop` then `ReplySuggested` `text:"commit"`. With `place = ["/dev/ttys001"]`, `offer == nil`. With `["/dev/ttys002"]`, `offer?.text == "commit"`.
  - `untaggedSessionStillShows`: s3 with no tty is the only session and `place = ["/dev/ttys009"]`. Then `current != nil`.
  - `emptyPlaceMeansAll`: `place = []` gives the newest session.
  - `sessionStartKeepsTTY`: after `SessionStart` with tty ttys004, `sessions["s4"]?.tty == "/dev/ttys004"`.
- [ ] **Step 2: Run `make test`.** Expected: compile FAIL (`place` and `tty` don't exist yet).
- [ ] **Step 3: Implement.** Add `tty` to `Session` (set from `e["ctb_tty"]` on every event, including after the reset in `SessionStart`) and `var place: Set<String> = []`. Add a private `visible` that filters `sessions` by `place`. `current`, `offer` and `lookForRecap()` read from `visible` instead of `sessions`.
- [ ] **Step 4: Run `make test`.** Expected: all checks pass, exit 0.
- [ ] **Step 5: Commit.** `git commit -m "Show only the session in the terminal you are using"`

### Task 3: Detector works out the place

**Files:**
- Modify: `Sources/Detector.swift`
- Modify: `tests/main.swift`, `Makefile` (add `Sources/Detector.swift` to the test build)

**Interfaces:**
- Produces:
  - `struct Detector.Processes { init(ps: String) }` parses the `ps -axo pid=,ppid=,tty=,comm=` text.
  - `static func claudeTerminals(under host: pid_t, in p: Processes) -> [String]`, the existing logic made pure.
  - `static func claudeTerminal(inShell shell: pid_t, in p: Processes) -> String?`: the tty of a `claude` whose parent is `shell`, or of `shell` itself if that process is `claude`.
  - `static func place(ready: [String], focused: String?) -> [String]`: `[focused]` if it is in `ready`, else `ready`.
  - `static func scan(host: NSRunningApplication, focusedShell: pid_t?) -> (ready: [String], place: [String])`. This replaces the current `claudeTerminals(in:)`. `focusedShell` is used only when the host is VS Code. In Terminal, `ready` is the selected tab and so is `place`.

- [ ] **Step 1: Add tests.** Fixture ps text:
  - VS Code is 100. Its helper 200 runs zsh 300 → claude 301 (ttys001) and zsh 400 → claude 401 (ttys002), plus zsh 500 with no claude (ttys005).
  - Terminal is 600 → login 601 → zsh 602 → claude 603 (ttys003).

  Checks:
  - `claudeTerminals(under: 100)` sorted is `["/dev/ttys001", "/dev/ttys002"]`.
  - `claudeTerminal(inShell: 400) == "/dev/ttys002"`.
  - `fallsBackWhenFocusedHasNoClaude`: `claudeTerminal(inShell: 500) == nil`, and `place(ready: both, focused: nil) == both`.
  - `place(ready: both, focused: "/dev/ttys002") == ["/dev/ttys002"]`.
  - `place(ready: both, focused: "/dev/ttys003") == both`. A terminal outside the front app is ignored.
- [ ] **Step 2: Run `make test`.** Expected: compile FAIL.
- [ ] **Step 3: Implement.** Refactor the ps parsing into `Processes`, then add the functions above. `scan` runs `ps` once.
- [ ] **Step 4: Run `make test`.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "Work out which Claude terminal is in front"`

### Task 4: AppDelegate wires focus to the bar

**Files:**
- Modify: `Sources/main.swift`

**Interfaces:**
- Consumes: `Detector.scan(host:focusedShell:)`, `Model.place`, `Model.lookForRecap()`, `Bar.refresh(tick:)`.
- Produces: socket event `{"hook_event_name":"CTBFocus","pid":<Int>}` handled by the app.

- [ ] **Step 1: Implement.**
  - On `CTBFocus`, store `focusedShell` and call `evaluate()`.
  - `evaluate()` uses `scan`. It sets `Detector.ready` and the terminals for suggestions and voice from `ready`, and sets `model.place` from `place`.
  - When `place` changes: call `model.lookForRecap()` and `bar.refresh(tick:)` straight away.
  - If `evaluate()` is called while `checking`, set a flag and run it once more when the current check ends.
- [ ] **Step 2: Build with `make`.** Expected: compiles with no errors.
- [ ] **Step 3: Manual check of the dropped-focus case.**
  - Start two fake Claude terminals in VS Code. In each, run `cp /bin/sleep "$SCRATCH/claude"; "$SCRATCH/claude" 900`.
  - Send each one a distinct `PreToolUse` with its `ctb_tty` through `nc -U`.
  - Send two `CTBFocus` 50 ms apart, the second for terminal B.
  - `screencapture -b` shows B's label.
- [ ] **Step 4: Commit.** `git commit -m "Switch the bar when the terminal in front changes"`

### Task 5: The VS Code extension

**Files:**
- Create: `vscode/package.json` (name `claude-touchbar`, publisher `claudetouchbar`, version `0.1.0`, `engines.vscode` `^1.75.0`, `activationEvents` `["onStartupFinished"]`, `main` `./extension.js`)
- Create: `vscode/extension.js`
- Create: `vscode/vsix/extension.vsixmanifest`, `vscode/vsix/[Content_Types].xml` (static. The Identity Id, Version and Publisher match package.json, and the engine property is `^1.75.0`)
- Create: `tests/extension_test.js`
- Modify: `Makefile`. Add a `vscode` target that zips into `build/claude-touchbar.vsix` with layout `extension.vsixmanifest`, `[Content_Types].xml`, `extension/package.json`, `extension/extension.js`. `test:` also runs `node tests/extension_test.js`.

**Interfaces:**
- Produces: `activate(context)` exported from `extension.js`. It sends `{"hook_event_name":"CTBFocus","pid":N}` when the focused window's active terminal changes, when its window gains focus, and once on start.

- [ ] **Step 1: Write `tests/extension_test.js`.**
  - Set `HOME` to a temp dir and start a `net` server on `$HOME/.claudetouchbar/sock`.
  - Stub `require('vscode')` through `Module._load` with a fake `window`: `state.focused`, `activeTerminal`, and event emitters for `onDidChangeActiveTerminal` and `onDidChangeWindowState`.

  Tests:
  - `sendsOnStart`: focused, active terminal pid 4242 → the server receives exactly `{"hook_event_name":"CTBFocus","pid":4242}`.
  - `sendsOnSwitch`: fire the terminal-change event with pid 4243 → 4243 received.
  - `unfocusedWindowSendsNothing`: `focused=false`, then a terminal change → nothing within 200 ms.
  - `noSocketNoThrow`: close the server, unlink the socket, fire a change → no exception.
- [ ] **Step 2: Run `node tests/extension_test.js`.** Expected: FAIL (module not found).
- [ ] **Step 3: Implement `extension.js`.**
  - `report()` returns early unless `window.state.focused`.
  - It awaits `activeTerminal?.processId`, then sends with `net.createConnection(sock).end(json)`.
  - Its `error` handler swallows errors.
- [ ] **Step 4: Run `make test && make vscode && unzip -l build/claude-touchbar.vsix`.** Expected: tests pass, and the four entries are listed.
- [ ] **Step 5: Commit.** `git commit -m "Add an optional VS Code extension that reports the active terminal"`

### Task 6: README, install on this Mac, end-to-end check

**Files:**
- Modify: `README.md`. Add an "Optional: VS Code extension" section after Install:
  - What it does: the bar switches the moment you change VS Code terminal tab.
  - Who needs it: skip it if you don't need that. Without it, the bar shows the most recent Claude session in VS Code, and Terminal's selected tab works either way.
  - How to install: `make vscode`, then Extensions → ⋯ → Install from VSIX… → `build/claude-touchbar.vsix`.
  - Privacy: it only talks to the app's local socket.
  - Also add one line to Install: rerun `python3 scripts/hooks.py install` after updating, so the new relay is copied.

- [ ] **Step 1: Write the README section.**
- [ ] **Step 2: Install.** Run `make install`, `python3 scripts/hooks.py install` and `make stop; make start`.
- [ ] **Step 3: Install the extension through VS Code's window using computer use** (Extensions view → ⋯ → Install from VSIX… → `build/claude-touchbar.vsix`). Confirm it appears under Installed.
- [ ] **Step 4: End-to-end.** In VS Code, run the two fake Claude terminals from Task 4 and send each a distinct label. Click each terminal tab and take `screencapture -b` within 1 s of the click. Expected: the label follows the tab. In Terminal, select this session's tab. Expected: its own label shows, not VS Code's.
- [ ] **Step 5: Commit.** `git commit -m "Explain the optional VS Code extension"`
