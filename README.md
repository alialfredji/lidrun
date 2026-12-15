<p align="center">
  <img src="docs/icon.png" width="128" alt="lidrun icon: a laptop with the lid almost shut and light coming out of the gap">
</p>

<h1 align="center">lidrun</h1>

<p align="center">Keeps Claude Code and Codex running when you close your MacBook.</p>

<p align="center"><a href="https://alialfredji.github.io/lidrun/">alialfredji.github.io/lidrun</a></p>

You start a long task, close the lid, put the Mac in your bag. Normally the Mac sleeps and the agent stops.
With lidrun the Mac stays awake while an agent is working, then goes back to normal sleep as soon as it's done.

<p align="center">
  <img src="docs/screenshots/menu-working.png" width="340" alt="lidrun menu: keeping the Mac awake while two agents work">
  <img src="docs/screenshots/menu-working-dark.png" width="340" alt="the same menu in dark mode">
</p>

## Install

Paste this in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/alialfredji/lidrun/main/install.sh | bash
```

It puts Lidrun in Applications and opens it. The welcome window does the rest with one click:
**Set up everything**. It asks for your password once, for lid-closed mode.

<p align="center">
  <img src="docs/screenshots/welcome.png" width="480" alt="lidrun welcome window with the setup steps">
</p>

Needs macOS 14 (Sonoma) or newer, on Apple Silicon or Intel.
Run the same line again to update.

**Codex:** Codex asks you to approve new hooks once. Open `codex`, type `/hooks` and approve the lidrun entries.

<details>
<summary>Install from source instead</summary>

Needs Xcode or the Swift toolchain.

```sh
git clone https://github.com/alialfredji/lidrun.git
cd lidrun
./scripts/install.sh          # builds the app and sets up the service, hooks, CLI and login item
```

Then open Lidrun and click **Install…** next to Lid-closed mode, or run `lidrun helper install`.
</details>

## What it does

- Holds the Mac awake **only while an agent is working**. The screen can still turn off.
- Keeps it awake **with the lid closed** too, through a small helper you approve once.
- When an agent stops to ask you something, it holds for 5 more minutes, then lets the Mac sleep until you answer.
- Lets the Mac sleep when the **battery hits 20%** or the Mac **gets too hot**. You pick both.
- Shows each session by **its own name** ("Fix the checkout flow"), the same name Claude Code and Codex give it.
- Shows **who needs you**: an orange "needs your OK" or "asking you something" when an agent waits on a permission or a question, and a blue "done, your turn" when it finished and waits for your reply. Those come first in the list, and a hand shows in the menu bar.
- Click a session to **go straight to its tab**: Terminal, iTerm2, Ghostty and cmux by asking the app, Warp by switching tabs for you (needs Accessibility, one switch in Settings), VS Code and Cursor by opening the folder's window.
- Stops holding when an agent goes quiet or its process exits.
- Safety switch: if the helper hears nothing from lidrun for 30 seconds, normal sleep comes back and a closed Mac goes to sleep. A crash can't leave your Mac awake in your bag.
- Everything stays on your Mac. No account, no server, no analytics.

## Instead of caffeinate

If you run `caffeinate` to keep the Mac up, lidrun covers that too:

- **Stay awake** in the menu: for 1, 3 or 8 hours, or **until you turn it off**.
- Unlike `caffeinate`, it also works **with the lid closed**, and still lets go at your battery floor or when the Mac gets too hot.
- Want the screen on too, like `caffeinate -d`? Turn on **Keep the screen on** in the Stay awake menu.
- From the terminal: `lidrun stay-awake always`, `lidrun stay-awake 90` or `lidrun stay-awake off`.

<p align="center">
  <img src="docs/screenshots/menu-always.png" width="340" alt="lidrun menu with Stay awake always on">
  <img src="docs/screenshots/menu-battery.png" width="340" alt="lidrun menu letting the Mac sleep because the battery hit the floor">
</p>

## Settings

Click the menu bar icon, then **Settings…**

<p align="center">
  <img src="docs/screenshots/settings-general.png" width="420" alt="Settings, General page">
  <img src="docs/screenshots/settings-agents.png" width="420" alt="Settings, Agents page">
</p>
<p align="center">
  <img src="docs/screenshots/settings-safety.png" width="420" alt="Settings, Battery and heat page">
  <img src="docs/screenshots/settings-about.png" width="420" alt="Settings, About page">
</p>

| Setting | Default | What it does |
|---|---|---|
| Keep the Mac awake while agents work | on | The main switch. |
| Keep running with the lid closed | on | Needs the helper. |
| Stay awake | only for agents | 1, 3 or 8 hours, or until you turn it off. |
| Keep the screen on too | off | Only while Stay awake is on. Agents alone never keep the screen on. |
| Let the Mac sleep at | 20% battery | Only on battery. |
| Let the Mac sleep when it gets | Hot, for 5 minutes | Warm, Hot, or only when too hot. |
| When an agent waits for you, stay awake | 5 minutes | Time to answer a permission question. |
| Treat a silent agent as stopped after | 10 minutes | For agents that crash without a goodbye. |
| Or, while a command runs, after | 45 minutes | Long builds and test runs are quiet. |
| Connected agents | Claude Code and Codex | Connect or disconnect each one. |
| Go straight to the right tab | asks once | Accessibility, for Warp and other apps without a scripting API. |
| Show how many agents are working | on | A number next to the menu bar icon. |
| Open at login | on | |

The same settings from the terminal: `lidrun config` and `lidrun config set <key> <value>`.

## Raycast

![Lidrun in Raycast](docs/screenshots/raycast.png)

The Raycast extension lives in [`raycast/`](raycast). It needs the Lidrun app.

| Command | What it does |
| --- | --- |
| Lidrun | Everything in one list: on or off, lid closed, stay awake, battery and heat, and your agents. |
| Go to Agent | Your sessions, the ones that need you first. Enter opens the right tab. |
| Turn Lidrun on or off | One keystroke, no window. |
| Stay Awake | 1, 3 or 8 hours, or until you turn it off. Keep the screen on too. |
| Lidrun Settings | Battery floor, heat limit and the other settings in a form. |

Install it from this repo:

```sh
cd raycast && npm install && npx ray build
```

Raycast talks to the app through `lidrun://` links (`lidrun://jump?id=…`, `lidrun://settings`), so going to a tab uses the app's Accessibility switch.

## Terminal

```
lidrun status                  what's running and what the Mac will do
lidrun agents                  agents with their session names and the app they run in
lidrun on | off
lidrun lid on | off            lid-closed mode
lidrun stay-awake 90|always|off
lidrun sleep                   let go of everything and sleep now
lidrun config set batteryFloorPercent 30
```

```
$ lidrun status
HOLDING AWAKE, lid closed too
  - Codex working in api
  - Claude Code working in web-app

Agents:
  Codex        working  api      (12s in state, 2 tools, running Bash)
  Claude Code  working  web-app  (3m in state, 41 tools)

Mac:     on battery, battery 86%, heat nominal, lid open
Helper:  holding lid sleep off
Rules:   battery floor 20%, heat limit serious for 5 min, lid-closed mode on
Power assertion held: yes
```

Logs: `~/Library/Logs/lidrun/daemon.log` and `/var/log/lidrun-helper.log`.

## How it works

```
Claude Code / Codex ──hook──▶ lidrun hook ──socket──▶ lidrun daemon ──socket──▶ root helper
   (every event)               (exits in ms)          (decides, holds the       (pmset disablesleep,
                                                        idle-sleep assertion)     30 s watchdog)
```

1. **Hooks.** lidrun adds a hook to `~/.claude/settings.json` and `~/.codex/hooks.json` for each agent event
   (prompt sent, tool started, tool finished, waiting for permission, turn finished, session ended).
   Your other hooks are left alone and the files are backed up first.
2. **Daemon.** A per-user LaunchAgent tracks every session and decides every few seconds:
   anything working? battery above the floor? not too hot? If yes it takes a macOS power assertion
   (`PreventUserIdleSystemSleep`, the same thing `caffeinate -i` does).
3. **Helper.** macOS always sleeps when the lid closes, so lid-closed mode needs root: a tiny LaunchDaemon that runs
   `pmset -a disablesleep 1` while the daemon checks in, and `0` the moment it stops, gets too hot or the battery is nearly empty.
   It resets to normal sleep every time it starts.

## Uninstall

Settings, About, **Uninstall…**. Or:

```sh
lidrun uninstall everything    # hooks, background service, helper, CLI link, login item
rm -rf /Applications/Lidrun.app
```

## Notes

- A MacBook working in a closed bag gets warm. The heat and battery rules are there for that; keep them on.
- The app is signed ad hoc, not notarised by Apple. The install line above downloads it with `curl`, so macOS doesn't block it.
  If you download the zip in a browser instead, right-click Lidrun and choose **Open** the first time.
- Because of that ad hoc signature, macOS can forget the Accessibility switch after an update. If clicking a Warp session stops switching tabs, turn lidrun off and on again in System Settings > Privacy & Security > Accessibility.
  Building it yourself? `LIDRUN_SIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh` signs it with your own certificate, and the switch then survives updates.
- Warp has no way for other apps to pick a tab, so lidrun presses ⌘1 to ⌘9 until the session's name shows. It reaches the first 9 tabs, and a split pane only when it has focus.
- Built for macOS 26 (Liquid Glass) and still runs on macOS 14 and 15.

## Development

```sh
swift test                         # unit tests: decisions, hook parsing, config edits, helper watchdog
./scripts/integration-test.sh      # real daemon + helper in dry-run mode in a sandbox
./scripts/build-app.sh             # dist/Lidrun.app and dist/Lidrun.zip (universal)
./scripts/screenshots.sh           # re-shoot the README images
open Resources/lidrun.icon         # edit the app icon in Icon Composer
```

MIT licence.
