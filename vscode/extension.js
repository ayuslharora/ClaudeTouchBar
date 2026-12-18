// Tells ClaudeTouchBar which terminal you are using, so the Touch Bar shows the Claude session
// in it. It sends only the terminal's process id, and only to the app's socket on this Mac.
const vscode = require('vscode');
const net = require('net');
const os = require('os');
const path = require('path');

const SOCK = path.join(os.homedir(), '.claudetouchbar', 'sock');

function send(pid) {
  if (!pid) return;
  const c = net.createConnection(SOCK);
  c.on('error', () => {});          // the app isn't running: nothing to tell
  c.end(JSON.stringify({ hook_event_name: 'CTBFocus', pid }));
}

/** Reports the active terminal of this window, if this window is the one you are using. */
async function report() {
  if (!vscode.window.state.focused) return;
  const terminal = vscode.window.activeTerminal;
  if (!terminal) return;
  try { send(await terminal.processId); } catch {}
}

function activate(context) {
  context.subscriptions.push(
    vscode.window.onDidChangeActiveTerminal(report),
    vscode.window.onDidChangeWindowState((state) => { if (state.focused) report(); }),
  );
  report();
}

module.exports = { activate, deactivate() {} };
