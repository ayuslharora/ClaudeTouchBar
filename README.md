<p align="center">
  <img src="docs/banner.gif" alt="ClaudeTouchBar: the orange Claude mascot jumping, dancing in headphones, mixing chemicals, reading, hunting a bug with a magnifying glass, casting a spell and cooking on top of a Touch Bar" width="100%">
</p>

<p align="center">
  <img alt="macOS 12+" src="https://img.shields.io/badge/macOS-12%2B-141413">
  <img alt="Touch Bar MacBook Pro" src="https://img.shields.io/badge/Touch%20Bar-MacBook%20Pro-141413">
  <img alt="Swift, no dependencies" src="https://img.shields.io/badge/Swift-no%20dependencies-D97757">
  <img alt="No network access" src="https://img.shields.io/badge/network-none-D97757">
  <img alt="MIT licence for the code, not the artwork" src="https://img.shields.io/badge/code-MIT-141413">
</p>

**ClaudeTouchBar puts Claude Code on your MacBook Pro's Touch Bar.** See what Claude is
doing, how much of your plan is left and what you were last working on. Talk to Claude, pick
suggested words as you type, or answer a permission prompt, with one tap.

It appears only while `claude` is running in the app in front: in VS Code's terminal, or in the
selected tab of Apple's Terminal. Anywhere else you keep your normal Touch Bar, and brightness,
volume and the rest of the Control Strip always stay on the right.

<p align="center">
  <img src="docs/demo.gif" alt="Recording of the real Touch Bar: ready, word suggestions while typing, thinking, reading, editing, a permission prompt, done, the suggested reply commit and push being sent, then the recap gliding past" width="100%">
</p>

**Install it** by pasting this line into Terminal (you need [Homebrew](https://brew.sh)):

```sh
brew install ayuslharora/tap/claude-touchbar && brew services start claude-touchbar
```

Then follow [the few steps after installing](#install), where you'll also find a direct download.

## What you get

- **A mascot that acts out the work.** He experiments while Claude thinks, reads or plays
  detective when Claude reads, cooks or casts spells when Claude edits, and throws confetti when it's done. [Meet them all](#the-mascots).
- **Live status.** `Reading UserService.java`, `Editing LoginPage.java`, `Running npm`, with
  Claude Code's turning star while it's busy.
- **A fuel gauge for your plan.** The upper three quarters of the ring are your 5-hour limit,
  the lower quarter your weekly one. They drain as you go and turn red at 10%. The centre
  counts down to the next 5-hour reset, and a tap shows the exact numbers.
- **A recap when you come back.** After a few minutes away, Claude Code's one-line summary of
  the session glides past like a news ticker.
- **One-tap permissions.** **Allow · Always · Reject** take over the bar when Claude asks.
- **Talk.** Tap the mic to start Claude Code's own `/voice`. Press Return to stop and send, or
  tap again to stop and keep editing.
- **Word suggestions.** While you type to Claude, the bar offers the next words, as macOS does
  in other apps. They disappear 3 seconds after you stop, and stay away while you speak.
- **Send the suggested reply.** When Claude Code suggests what to say next, such as
  `commit and push`, it becomes a button. One tap sends it.
- **Private by design.** No network access, and nothing about your work is stored. [More](#privacy).

![Word suggestions while typing to Claude](docs/suggestions.png)
![A permission prompt on the Touch Bar: Allow, Always, Reject](docs/permission.png)
![Claude Code's suggested reply as a button: commit and push](docs/reply.png)
![The plan limits after tapping the ring](docs/limits.png)
![The session recap gliding along the Touch Bar](docs/recap.png)

## Install

You need a **MacBook Pro with a Touch Bar** (Apple silicon or Intel), **macOS 12 or later**, **VS Code** or
Apple's **Terminal**, and **Claude Code**. The limit ring also needs `jq`, which newer versions of macOS include.

**With [Homebrew](https://brew.sh),** one line in Terminal:

```sh
brew install ayuslharora/tap/claude-touchbar && brew services start claude-touchbar
```

**Or download it:** get **ClaudeTouchBar.zip** from the
[latest release](https://github.com/ayuslharora/ClaudeTouchBar/releases/latest), unzip it, move the app to
Applications and open it. It isn't notarized by Apple, so macOS stops it the first time: click **Done**, then
**Open Anyway** in System Settings → Privacy & Security.

Then:

1. **Click Connect** when the app asks to connect to Claude Code.
2. **Allow Accessibility:** System Settings → Privacy & Security → Accessibility →
   **ClaudeTouchBar**. The app uses it to press keys when you tap a
   button, and to see what you type to Claude for word suggestions.
3. **For Terminal,** click **Allow** when macOS asks whether ClaudeTouchBar may control Terminal. The
   app only asks it which tab is selected. You can change this later under Privacy & Security →
   Automation.
4. **For the mic,** turn on voice in Claude Code with `/voice`.

From then on, starting a Claude session opens the app by itself.

<details>
<summary>Building it from source</summary>

You need Apple's Command Line Tools. The mascot preview page also needs Python with Pillow.

```sh
git clone https://github.com/ayuslharora/ClaudeTouchBar && cd ClaudeTouchBar
make install    # build it and copy it to ~/Applications
make start
```

To update, run `git pull` and `make install`, then `make stop` and `make start`.
</details>

<details>
<summary>Keeping the permission across rebuilds</summary>

macOS ties Accessibility to an app's signature. If your keychain has a code-signing certificate
named `ClaudeTouchBar Local Signing` (self-signed is fine), `make` uses it and the permission
survives every rebuild. Without one, each changed build counts as a new app. Run this, then
switch it on again:

```sh
tccutil reset Accessibility dev.local.ClaudeTouchBar
```
</details>

<details>
<summary>What the <code>touchbar-reply</code> mod does</summary>

Claude Code shares its suggested reply only with mods, so this small one in `mod/` passes it to the
app. It changes nothing in Claude Code. It notices when the prompt box changes, to know whether the
suggestion is still there, but never sends what you type. A tap presses Right arrow to accept the
suggestion, and presses Return only once the mod confirms that it is in the box. It needs Claude Code
2.1.287 or later, with **Prompt suggestions** on in `/config`.
</details>

<details>
<summary>What connecting changes, and how to undo it</summary>

It backs up `~/.claude/settings.json`, then adds a small hook script to seven events (session
start and end, your prompts, tool use, notifications and finishing). If your status line command
starts with `input=$(cat);`, it also adds one step there to save your plan limits. Your status
line text stays the same. It also installs the `touchbar-reply` mod below. Each hook takes about
30 ms, sends nothing back to Claude and uses no tokens.

To undo it, run this in Terminal before you delete the app (with Homebrew, the app is in
`$(brew --prefix claude-touchbar)`):

```sh
/Applications/ClaudeTouchBar.app/Contents/MacOS/ClaudeTouchBar --disconnect
```

`--connect` does it again.
</details>

## Optional: VS Code extension

With several Claude sessions open, the bar shows the one in the terminal you're using. In Apple's
Terminal that's always the selected tab. In VS Code, the app can't see which terminal tab you're
in by itself, so it shows the Claude session that was active most recently.

If you run more than one Claude in VS Code and want the bar to switch **the moment you change
terminal tab**, install the small extension in `vscode/`. It tells the app which terminal is
active, and the bar shows that session's status, recap and suggested reply. With several Claudes in
VS Code, it's also what lets **Allow · Always · Reject** appear, as the app then knows which one
they would answer. If you don't need that, you don't need the extension: everything else works
without it.

```sh
make vscode    # makes build/claude-touchbar.vsix
```

Then in VS Code: **Extensions** → **⋯** → **Install from VSIX…** → pick `build/claude-touchbar.vsix`.

It's a few lines of plain JavaScript with no dependencies. It sends only the terminal's process
number, and only to the app's own socket on your Mac.

## The mascots

| | When | What he does |
|:---:|---|---|
| <img src="docs/ready.gif" width="150" alt="Dancing in headphones"> | **Ready** | Dances in his headphones while he waits for you |
| <img src="docs/thinking.gif" width="150" alt="Swaying until a light bulb comes on"> | **Thinking** | Sways and looks up until a light bulb comes on, beside lines like "Mulling it over…" |
| <img src="docs/scientist.gif" width="150" alt="A scientist in goggles checking the colour of a flask"> | **Thinking** | Mixes two chemicals, then holds the flask up to check the colour |
| <img src="docs/reading.gif" width="150" alt="Reading a book in glasses"> | **Reading or searching** | Puts his glasses on and turns the pages |
| <img src="docs/detective.gif" width="150" alt="A detective in a brown jacket finding a bug with a magnifying glass"> | **Reading or searching** | Searches the page with his magnifying glass until he finds the bug |
| <img src="docs/working.gif" width="150" alt="Cooking over a flame"> | **Editing or running** | Tosses dinner over a live flame |
| <img src="docs/wizard.gif" width="150" alt="A wizard in a purple hat filling a page with code"> | **Editing or running** | Waves his wand, and the code writes itself |
| <img src="docs/typing.gif" width="150" alt="Seen from the side, hammering a gray laptop with both hands"> | **Editing or running** | Hammers his laptop with one hand after the other |
| <img src="docs/needs-you.gif" width="150" alt="Hopping with wide eyes beside an exclamation mark"> | **Needs you** | Takes his headphones off and hops about until you answer |
| <img src="docs/done.gif" width="150" alt="Dancing happily in confetti"> | **Done** | Dances for joy in confetti |
| <img src="docs/resting.gif" width="150" alt="Asleep in a nightcap"> | **Resting** | Nods off in his nightcap after three quiet minutes, and sometimes wakes himself up |
| <img src="docs/classic.gif" width="150" alt="The classic mascot jumping and winking"> | **Any time** | The classic Claude takes turns too: he jumps, winks, waddles and spins |

When a moment has more than one mascot, they swap every 15 seconds. While Claude works, the
chef gets half of the turns.

### Add your own

1. Make a folder in `mascot/`, such as `mascot/4-mine`.
2. Add PNGs named after a moment: `idle`, `thinking`, `reading`, `working`, `alert`, `done` or
   `sleepy`. Number them to animate at 8 frames a second: `idle-1.png`, `idle-2.png`…
   110 × 60 pixels fills the space.
3. Run `make mascots`. It updates the Touch Bar without a rebuild, and refreshes a page that
   shows every mascot: `~/.claudetouchbar/mascots.html`.

## Tips

| To do this | Do this |
|---|---|
| Finish or fix the word you're typing | Tap a suggestion. It adds the space and offers the next word |
| Speak, then send | Tap the mic, talk, press Return |
| Send the suggested reply | Tap it |
| See your exact limits | Tap the ring, and they slide out of it. Tap again to close |
| See your time with Claude today, by project | Tap the mascot. Tap again to close |
| Get a recap right now | Type `/recap` in Claude |
| Turn recaps off | `/config` in Claude |
| Close the bar for now | Swipe left to right on the mascot or the text, then tap the cross |
| Turn word suggestions off | `defaults write dev.local.ClaudeTouchBar suggestions -bool NO`, then restart the app |
| Start or quit the app | `make start` or `make stop` |

## Good to know

- **The bar shows the session in the terminal you're using:** Terminal's selected tab, or in VS Code
  the most recent Claude session ([or the tab you're in, with the extension](#optional-vs-code-extension)).
- **Allow, Always and Reject appear only when the app is sure which terminal is in front.** With
  several Claudes in VS Code and no extension it can't be, so the bar says what Claude needs and you
  answer in the terminal.
- **The buttons press keys in the window in front.** Without the extension, the app can't tell when
  you're in a plain VS Code terminal beside your only Claude, so click in the Claude terminal before
  you tap. Do the same for the mic.
- **Always presses `2`.** On a prompt with only Yes and No, that can mean No.
- **It relies on a private Apple API** to show the bar over other apps. If a macOS update removes
  it, the app quits and you keep your normal Touch Bar.

## Privacy

- **No network code.** The app never goes online.
- **Only names are shown:** the tool, the file name or the program. For commands that start with
  settings such as `API_KEY=…`, those settings are never shown.
- **Local events.** Claude Code's hooks pass each event, including your prompts, to a socket that
  only your macOS user can open. The app uses what it shows and keeps none of it.
- **Your typing.** To suggest words, the app sees key presses while the bar is up. It keeps one
  only if Claude's own terminal received it at that moment, so your code and other terminals are
  ignored. It remembers the current line, in memory only, and forgets it
  when you press Return, click or switch apps. The suggestions come from macOS, on your Mac.
- **The recap** comes from the end of the session log that Claude Code keeps in `~/.claude`. The
  app takes only the recap line.
- **Plan limits** are saved as percentages and reset times, and nothing else.
- **Claude Today** adds up your time from the same logs. It uses only the time and folder of each
  line, never your messages, and saves nothing.
- **The VS Code extension** (optional) sends the active terminal's process number to the app's
  socket, and nothing else.
- **Your voice** goes through Claude Code's own `/voice`. The app never uses the microphone.

## Uninstall

Disconnect it from Claude Code first, then remove the app. If you downloaded it:

```sh
/Applications/ClaudeTouchBar.app/Contents/MacOS/ClaudeTouchBar --disconnect
osascript -e 'tell application id "dev.local.ClaudeTouchBar" to quit'
rm -r /Applications/ClaudeTouchBar.app ~/.claudetouchbar
tccutil reset Accessibility dev.local.ClaudeTouchBar
```

If you built it from source, use `~/Applications` instead of `/Applications`. With Homebrew:

```sh
$(brew --prefix claude-touchbar)/ClaudeTouchBar.app/Contents/MacOS/ClaudeTouchBar --disconnect
brew services stop claude-touchbar && brew uninstall claude-touchbar
rm -r ~/.claudetouchbar
```

If you installed the VS Code extension, uninstall **ClaudeTouchBar** in VS Code's Extensions view.
To drop only the extension and keep the app, restart the app afterwards with `make stop` and `make start`.

## Licence

The code is under the [MIT licence](LICENSE). **The mascots and the pictures of them are not**: the orange
Claude mascot and the Claude FM artwork belong to Anthropic. [What the licence covers](NOTICE.md).
