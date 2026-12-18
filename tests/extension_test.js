// Tests vscode/extension.js with a stand-in for VS Code and a real socket in a temporary HOME.
const fs = require('fs'), net = require('net'), os = require('os'), path = require('path'), Module = require('module');

const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ctb-ext-'));
process.env.HOME = home;
fs.mkdirSync(path.join(home, '.claudetouchbar'));
const sock = path.join(home, '.claudetouchbar', 'sock');

function emitter() {
  const fns = [];
  const on = (fn) => { fns.push(fn); return { dispose() {} }; };
  on.fire = (x) => fns.forEach((f) => f(x));
  return on;
}
const terminal = (pid) => ({ processId: Promise.resolve(pid) });
const window = {
  state: { focused: true },
  activeTerminal: terminal(4242),
  onDidChangeActiveTerminal: emitter(),
  onDidChangeWindowState: emitter(),
};
const realLoad = Module._load;
Module._load = (name, ...rest) => (name === 'vscode' ? { window } : realLoad(name, ...rest));

let received = [];
const server = net.createServer((c) => { let d = ''; c.on('data', (x) => (d += x)); c.on('end', () => received.push(d)); });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failed = false;
const check = (ok, name, detail) => { console.log(ok ? `ok   ${name}` : `FAIL ${name}: ${detail}`); if (!ok) failed = true; };

(async () => {
  await new Promise((r) => server.listen(sock, r));
  const ext = require(path.join(__dirname, '..', 'vscode', 'extension.js'));
  ext.activate({ subscriptions: [] });
  await sleep(200);
  check(received.length === 1 && received[0] === '{"hook_event_name":"CTBFocus","pid":4242}', 'sendsOnStart', JSON.stringify(received));

  received = [];
  window.activeTerminal = terminal(4243);
  window.onDidChangeActiveTerminal.fire(window.activeTerminal);
  await sleep(200);
  check(received.length === 1 && JSON.parse(received[0]).pid === 4243, 'sendsOnSwitch', JSON.stringify(received));

  received = [];
  window.onDidChangeWindowState.fire({ focused: true });
  await sleep(200);
  check(received.length === 1 && JSON.parse(received[0]).pid === 4243, 'sendsWhenWindowFocused', JSON.stringify(received));

  received = [];
  window.state.focused = false;
  window.onDidChangeActiveTerminal.fire(terminal(4244));
  await sleep(200);
  check(received.length === 0, 'unfocusedWindowSendsNothing', JSON.stringify(received));

  window.state.focused = true;
  received = [];
  window.activeTerminal = undefined;
  window.onDidChangeActiveTerminal.fire(undefined);
  await sleep(200);
  check(received.length === 1 && JSON.parse(received[0]).pid === 0, 'saysWhenNoTerminal', JSON.stringify(received));

  received = [];
  const slow = { processId: sleep(150).then(() => 5001) };
  window.activeTerminal = slow;
  window.onDidChangeActiveTerminal.fire(slow);
  window.activeTerminal = terminal(5002);
  window.onDidChangeActiveTerminal.fire(window.activeTerminal);
  await sleep(350);
  check(received.length === 1 && JSON.parse(received[0]).pid === 5002, 'ignoresLateAnswerFromLeftTerminal', JSON.stringify(received));

  received = [];
  window.activeTerminal = { processId: sleep(150).then(() => 5003) };
  window.onDidChangeActiveTerminal.fire(window.activeTerminal);
  window.state.focused = false;
  await sleep(350);
  check(received.length === 0, 'ignoresLateAnswerAfterLosingFocus', JSON.stringify(received));
  window.state.focused = true;

  await new Promise((r) => server.close(r));
  try { fs.unlinkSync(sock); } catch {}
  let threw = false;
  process.once('uncaughtException', () => { threw = true; });
  try { window.onDidChangeActiveTerminal.fire(terminal(4245)); } catch { threw = true; }
  await sleep(200);
  check(!threw, 'noSocketNoThrow', 'an error escaped');

  fs.rmSync(home, { recursive: true, force: true });
  process.exit(failed ? 1 : 0);
})();
