# Agent Status

**English** · [Polski](README.pl.md)

A macOS menu bar app that shows what your Claude Code sessions are doing, so you can step away from the desk. When an agent waits for your decision, fails or finishes, you get a notification on the Mac and on your phone.

![Board with all sessions](docs/images/board.webp)

## What it does

- **Menu bar counters**: a coloured dot and a number for each non-zero state, e.g. 🟡1 🔴1 🔵2; a single dot when nothing is waiting or running. In the settings you can switch to number tiles, coloured numbers only (`1 1 5` or `1/1/5`), the most urgent state only, or the states in turn every 4 seconds, when the menu bar is crowded.
  🟡 waiting for your decision · 🔴 error · 🔵 in progress · 🟢 done. The yellow can be changed with `needsInputColor` in the config, e.g. `"#FF2D92"`.
- **Popover** under the dot: active sessions with name, project, account and a one-line summary; click a row for the full text. One-click mute: 1/4/8/12 hours or until you are back.
- **Board** (separate window): columns *In progress / Waiting for you / Done / Error / Dormant*. Subagents are listed inside their parent's card, each with its own dot. Finished sessions with no message for `dormantAfterHours` (default 6) move to *Dormant*; resuming one brings it back. You can also drag a waiting or failed card to *Dormant* yourself (or right-click → *Put to sleep*): it stops counting in the menu bar and sends no reminders until the session has news. Drag it back (or *Wake up*) to return it to its column. The other columns follow the real state, so cards cannot be moved between them.
- **Usage limits**: when an account hits its Claude limit, its cards keep their columns with a "paused until 21:00" note, do not count in the menu bar and never turn into errors. The menu bar shows a grey pause sign instead, with the number of paused accounts when you use more than one. One notification per account when the limit is reached and one when it is over (sessions then wait to be resumed).
- **Help** (*Help* in the menu bar panel, or *?* on the board): what each column means and how to move cards, with screenshots and a short video, in Polish and English.
- **Notifications**: macOS banners, plus phone pushes through [ntfy](https://ntfy.sh) for "waiting" and "error" (optionally "done"). A session still waiting is announced again every 10 minutes, less often the longer it waits (×2 each hour, at most hourly).
- **No clock hours**: reminders follow your activity (keyboard or mouse on the Mac, or a prompt to Claude from any device). After 30 minutes without activity you are "away", which can mean *notify* (phone) or *quiet* (one summary when you are back). This works the same for shift work, nights and days off.
- **Several Claude accounts**: every `~/.claude*` config dir is read; a session seen by two accounts appears once, under its real title.
- **Claude Desktop** (Code tab) sessions are read too.
- **Polish and English**: the app follows the macOS language. To choose per app: System Settings → General → Language & Region → Applications.

Read-only: the app never writes into Claude's own files.

<img src="docs/images/popover.webp" alt="Popover under the menu bar dot" width="360"> <img src="docs/images/phone.webp" alt="Phone notification through ntfy" width="420">

## Install

Requires macOS 14 (Sonoma) or newer, on Apple silicon or Intel. One command downloads the latest release, checks its SHA-256 and installs `~/Applications/Agent Status.app`:

```sh
curl -fsSL https://raw.githubusercontent.com/lukaszzychal/agent-status-bar/main/install.sh | bash
```

It asks whether to add the Claude Code hook (recommended, see "Why the hook"; it needs `jq`, built into macOS 15, otherwise `brew install jq`). Run the same command to update. Options: `AGENT_STATUS_VERSION=v0.3.0` for a given release, `AGENT_STATUS_HOOKS=yes|no` to answer up front. The script is short; read it first if you like: [install.sh](install.sh).

The app is signed ad hoc, not notarised by Apple: it runs when installed this way, but a zip downloaded through a browser is blocked by Gatekeeper. To start it at login: popover → *Phone and settings* → *Open at login*.

To uninstall: quit the app, delete `~/Applications/Agent Status.app` and `~/.agent-status`, and remove the hook with `scripts/install-hooks.sh --remove` (from a clone of this repo).

### Build from source

Needs Xcode or the Swift toolchain (Swift 5.10+):

```sh
git clone https://github.com/lukaszzychal/agent-status-bar.git
cd agent-status-bar
scripts/build-app.sh --install        # builds and starts ~/Applications/Agent Status.app
scripts/install-hooks.sh              # recommended; --remove undoes it
```

Releases: bump `VERSION`, merge, then push a tag `v<VERSION>`; the *Release* workflow tests, builds a universal app and publishes `AgentStatus-macos.zip` with its checksum.

### Phone notifications

1. Install the ntfy app (iOS / Android).
2. Popover → *Phone and settings* → *Copy*, then subscribe to that address in ntfy.
3. *Send a test*.

The topic is random and stored in `~/.config/agent-status-bar/config.json` (mode 600). Anyone who knows it can read the feed, and messages (session name and summary) go through the public ntfy.sh server unless you set `ntfy.server` to your own instance.

### Why the hook

Claude never records an open permission dialog: the job stays "working" and the process "busy". `scripts/install-hooks.sh` adds a small hook (`PermissionRequest`, `Notification`, `UserPromptSubmit`, `PostToolUse(Failure)`, `PermissionDenied`, `Stop`, `SessionEnd`) that writes `~/.agent-status/events/<session>.json`. It prints nothing, so it never answers a prompt for you. The installer backs up `settings.json` first and can be run again safely.

### Icon missing on a notched MacBook

macOS hides menu bar items that do not fit beside the notch. On first launch the app places its item about 120 pt from the right edge; Cmd-drag it anywhere afterwards. To reset: `defaults delete dev.lukaszzychal.agent-status "NSStatusItem Preferred Position AgentStatus"`.

## Configuration

`~/.config/agent-status-bar/config.json` is created on first launch:

| Key | Default | Meaning |
|---|---|---|
| `accounts` | every `~/.claude*` dir | Claude config dirs to read, with a label |
| `ntfy.enabled`, `ntfy.server`, `ntfy.topic`, `ntfy.notifyDone` | on, ntfy.sh, random, off | phone pushes |
| `reminders` | 10 min, backoff ×2/h up to 60 min, away after 30 min, notify | also editable in the app: *Reminders and away…* |
| `retentionHours` | 72 | finished sessions without a process disappear after this |
| `dormantAfterHours` | 6 | finished sessions move to *Dormant* after this |
| `refreshSeconds` | 3 | how often files are read |
| `needsInputColor` | `#FFD60A` | colour of "waiting for you" |

## Data sources

| File | Gives |
|---|---|
| `<config>/sessions/<pid>.json` | live processes, busy/idle, name, cwd |
| `<config>/jobs/<id>/state.json` | background jobs: working/blocked/done, detail, result |
| `projects/<project>/<session>/subagents/*.meta.json` | subagents: type, description, finished |
| `projects/<project>/<session>.jsonl` | last message time and text, session titles |
| `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json` | Claude Desktop sessions |
| `~/.agent-status/events/*.json` | permission prompts and working/idle, from the hook |

These are Claude Code internals and may change; every field is optional and unknown states fall back to "working".

## Develop

```sh
swift test                         # all tests
swift run AgentStatus --dump       # print what the app sees, no UI
```

- `AgentStatusCore`: the domain (status mapping, merging accounts, reminders, quiet time). Pure: no file or network access, no UI text. Tests check results, not calls (`Tests/AgentStatusCoreTests`).
- `AgentStatus`: adapters and UI. Claude's files and the demo are two `SessionSource`s; ntfy and macOS notifications; SwiftUI views; Polish and English texts side by side in `tr("…", "…")` (`Localization.swift`, `Labels.swift`). Adapter tests use real temporary files (`Tests/AgentStatusTests`).
- CI runs `swift test` on every push and pull request.

### Demo mode (screenshots and video)

```sh
scripts/build-app.sh
open -n "build/Agent Status.app" --args --demo --demo-backdrop --open-board
```

`--demo` shows made-up sessions whose story plays out by itself (a session starts waiting after 12 s, is answered at 30 s, another one finishes at 42 s). It replaces the running copy for two minutes, saves nothing and sends no phone push unless `--demo-ntfy` is given. Other flags: `--demo-backdrop` (plain background over your windows), `--open-popover`, `--open-settings`, `--open-board`, `--open-reminders`, `--open-help`, `--demo-tour` (popover, then the board after 21 s). Add `-AppleLanguages "(en)"` for English.

## Author

**Łukasz Zychal** · [lukaszzychal.dev](https://lukaszzychal.dev/en/) · [LinkedIn](https://www.linkedin.com/in/lukaszzychal/)

Built with help from Claude Code.

## Licence

[GNU GPL v3.0](LICENSE) with one additional term (see [NOTICE](NOTICE)): you may use, copy and change the app for free; a changed version you share must stay under the same licence, with its source, and must keep the author's name and a link to this repository.
