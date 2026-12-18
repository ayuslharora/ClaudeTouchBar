# The bar follows the terminal you're using

## Why

You run several Claude sessions at once: in VS Code's terminals and in Apple's Terminal. The bar
shows whichever session spoke last, wherever it is. So in Terminal you can see the recap of a
VS Code session. The bar should show the session in the terminal you are using, and in VS Code
switch the moment you switch terminal tabs.

## Goals

- In Terminal, the bar shows the session in the selected tab.
- In VS Code, with the optional extension, the bar shows the session in the active terminal and
  switches as soon as you change terminal tab or VS Code window.
- In VS Code without the extension, the bar shows the most recent session running in VS Code
  (never one from Terminal).
- Status, recap, suggested reply and Allow / Always / Reject all belong to that one session.
- README: an "Optional: VS Code extension" section saying what it does and that it isn't needed
  if you don't need instant switching between VS Code terminals.

## Non-goals

- No extra polling. Terminal's selected tab is still checked once a second, as today.
- No notice for sessions in other terminals (for example one waiting for permission). Possible later.
- The plan-limit ring does not change. It covers your whole account.
- The mic's wave not showing is a separate fix, done after this.

## Anti-goals

- Allow / Always / Reject must never act on a session other than the one in front of you.
- Nothing leaves the Mac. The extension only writes to the app's existing local socket.

## Approaches considered (for VS Code)

| | Instant | Exact | Trade-off |
|---|---|---|---|
| **Helper extension (chosen)** | yes | yes | one optional install |
| Read VS Code's tabs through Accessibility | polled | no | tabs share names like "claude"; breaks with VS Code updates |
| Last terminal you typed in | no | yes | clicking a tab does nothing until you type |
| Window title vs project folder | yes | no | terminals in one window look the same |

Chosen: the extension. VS Code is the only thing that knows which terminal tab is active, and its
API gives that terminal's shell process directly.

## Design

1. **Each event says which terminal it came from.** `relay.sh` finds its terminal by walking up its
   parent processes to the first one with a tty (Claude's). It adds `"ctb_tty":"/dev/ttysNNN"` to
   the event before passing it on. It still never blocks Claude, and still opens the app on
   SessionStart if the app isn't running.
2. **The model keeps the tty per session** and picks sessions from a "where you are" set of ttys:
   permission first, otherwise the most recent. `current`, `offer` and `lookForRecap` all use it.
   Sessions with no tty (an old relay) still count, so nothing breaks before `hooks.py install` is
   run again.
3. **Where you are:**
   - Terminal: the selected tab's tty (already worked out by `Detector`).
   - VS Code with the extension: the extension sends
     `{"hook_event_name":"CTBFocus","pid":<shell pid>}` when the active terminal changes, when a
     VS Code window gains focus, and when it starts. The app finds the `claude` whose parent is that
     shell and uses its tty. Each VS Code window has its own copy of the extension, so the latest
     message wins.
   - VS Code without the extension, or when the active terminal has no Claude in it: every Claude
     terminal under VS Code, so the most recent one is shown.
   Allow / Always / Reject appear only when it is certain which one terminal is in front, and it is
   the one asking. Otherwise the bar shows what Claude needs, without buttons. A session with no
   terminal (tag `""`) is never shown, and a terminal shows only its newest session.
4. **Switching updates the bar straight away:** a focus change redraws at once and looks for that
   session's recap without waiting for the 5-second timer.
5. **Extension:** a plain JavaScript VS Code extension (`vscode/`: `package.json`, `extension.js`).
   It doesn't need to be built and has no dependencies. It uses `window.activeTerminal`,
   `onDidChangeActiveTerminal`, `onDidChangeWindowState` and `Terminal.processId`, and writes to
   `~/.claudetouchbar/sock` with Node's `net`. It does nothing if the socket is missing.
   `make vscode` packs it into `build/claude-touchbar.vsix` using `zip` only.
6. **Installing on this Mac:** Claude installs the .vsix through VS Code's own window
   (Extensions → ⋯ → Install from VSIX…) using computer use.

## Left to the builder

- Exact names of identifiers and files, how the ps walk is coded, and how events are deduplicated.
- Whether `Detector` keeps the VS Code focus or `AppDelegate` does.
