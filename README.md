# lidrun

Keeps Claude Code and Codex running when you close your MacBook.

You start a long task, close the lid, put the Mac in your bag. Normally the Mac sleeps and the agent stops.
With lidrun the Mac stays awake while an agent is working, then goes back to normal sleep as soon as it's done.

<p>
  <img src="docs/screenshots/menu-working.png" width="320" alt="lidrun menu: keeping the Mac awake while two agents work">
  <img src="docs/screenshots/menu-battery.png" width="320" alt="lidrun menu: letting the Mac sleep because the battery hit the floor">
</p>

## What it does

- Holds the Mac awake **only while an agent is working**. The screen can still turn off.
- Keeps it awake **with the lid closed** too, through a small root helper you approve once.
- When an agent stops to ask you something, it holds for 5 more minutes, then lets the Mac sleep until you answer.
- Lets the Mac sleep when the **battery hits 20%** (you can change it) or the Mac **gets too hot**.
- Stops holding when an agent goes quiet or its process exits.
- Safety switch: if the helper hears nothing from lidrun for 30 seconds, normal sleep comes back and a closed Mac goes to sleep. A crash can't leave your Mac awake in your bag.
- Everything stays on your Mac. No account, no server, no analytics.

<p>
  <img src="docs/screenshots/menu-waiting.png" width="320" alt="lidrun menu: an agent is waiting for you">
  <img src="docs/screenshots/menu-idle.png" width="320" alt="lidrun menu: idle, the Mac sleeps normally">
</p>

## How it works

```
Claude Code / Codex ──hook──▶ lidrun hook ──socket──▶ lidrun daemon ──socket──▶ root helper
   (every event)               (exits in ms)          (decides, holds the       (pmset disablesleep,
                                                        idle-sleep assertion)     30 s watchdog)
```

1. **Hooks.** `lidrun install` adds a hook to `~/.claude/settings.json` and `~/.codex/hooks.json` for each agent event
   (prompt sent, tool started, tool finished, waiting for permission, turn finished, session ended).
   Your other hooks are left alone and the files are backed up first.
2. **Daemon.** A per-user LaunchAgent tracks every session and decides once every few seconds:
   anything working? battery above the floor? not too hot? If yes it takes a macOS power assertion
   (`PreventUserIdleSystemSleep`, the same thing `caffeinate -i` does).
3. **Helper.** macOS always sleeps when the lid closes, so lid-closed mode needs root: a tiny LaunchDaemon that runs
   `pmset -a disablesleep 1` while the daemon checks in, and `0` the moment it stops, gets too hot or the battery is nearly empty.
   It resets to normal sleep every time it starts.

## Install

Needs macOS 14+ and Xcode or the Swift toolchain.

```sh
git clone https://github.com/alialfredji/lidrun.git
cd lidrun
./scripts/install.sh          # app, CLI, background service, agent hooks
lidrun helper install         # lid-closed mode (asks for your admin password once)
```

Then restart running agent sessions so they load the hooks.

**Codex:** Codex asks you to approve new hooks once. Open `codex`, type `/hooks` and approve the lidrun entries.

## Use

Click the laptop icon in the menu bar, or:

```
lidrun status                  what's running and what the Mac will do
lidrun on | off
lidrun lid on | off            lid-closed mode
lidrun stay-awake 90 | off     hold for 90 minutes, agents or not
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

Settings (`lidrun config`): `batteryFloorPercent` (20), `maxThermal` (serious), `hotMinutes` (5),
`waitingGraceMinutes` (5), `staleMinutes` (10), `staleInFlightMinutes` (45), `lidClosedMode`, `enabled`.

Logs: `~/Library/Logs/lidrun/daemon.log` and `/var/log/lidrun-helper.log`.

## Uninstall

```sh
lidrun uninstall everything    # hooks, background service, menu app login item, helper
rm -rf /Applications/Lidrun.app ~/.local/bin/lidrun
```

## Notes

- A MacBook working in a closed bag gets warm. The heat and battery rules are there for that; keep them on.
- Build is signed ad hoc for your own Mac. It is not notarised.

## Development

```sh
swift test                         # unit tests: decisions, hook parsing, config edits, helper watchdog
./scripts/integration-test.sh      # real daemon + helper in dry-run mode in a sandbox
./scripts/screenshots.sh           # re-shoot the README images
```

MIT licence.
