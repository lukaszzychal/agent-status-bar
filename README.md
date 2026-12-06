# Agent Status

A macOS menu bar app that shows what your Claude Code sessions are doing, so you can step away from the desk.

- **Menu bar counters**: a coloured dot and a number for each non-zero state, e.g. 🟡1 🔴1 🔵2; a single dot when nothing is waiting or running.
  🟡 waiting for your decision (colour set by `needsInputColor` in config, e.g. `"#FF2D92"`) · 🔴 error · 🔵 working · 🟢 done
- **Popover**: every session from the last 72 h with name, project, account and a one-line summary of what it did.
- **Board** (separate window): a Kanban with *W trakcie / Czeka na Ciebie / Zrobione / Błąd / Uśpione* columns; subagents are listed inside their parent's card, each with its own dot.
  Finished sessions with no message for `dormantAfterHours` (default 6) move to the narrow *Uśpione* column and out of the popover; resuming one brings it back to *W trakcie*. Waiting sessions never go dormant, except a job whose process ended more than `retentionHours` ago: it moves to *Uśpione* marked „Czekało na Ciebie”, without reminders.
  Activity time is the last message in the transcript, not the file dates Claude rewrites in the background.
- **Notifications**: macOS banners, plus phone pushes through [ntfy](https://ntfy.sh) for "waiting" and "error" (and optionally "done"). A session still waiting is announced again every 10 minutes, less often the longer it waits (×2 each hour, at most hourly), back to 10 minutes when you return.
  No clock hours: it follows your activity (keyboard or mouse on the Mac, or a prompt to Claude from any device). After 30 minutes without activity you are "away", and away can mean *notify* (phone) or *quiet* (one summary when you are back). The popover also has a one-click mute: 1/4/8/12 hours or until you are back. Settings: popover → *Telefon i ustawienia* → *Przypomnienia i nieobecność…*.
- **Several Claude accounts**: every `~/.claude*` config dir is read; a session seen by two accounts (shared `projects/`) appears once. Its name comes from the shared transcript (`/rename` title, agent name, AI title) unless it was renamed by hand, because the other account often has only a name made from the folder (`portfolio360-f9`).
- **Claude Desktop** (Code tab) sessions are read too, from their post-turn summaries; the hook adds "working" and permission prompts.
- Click a row in the popover to see its full text; the board always shows full text.

The UI is in Polish. Read-only: the app never writes into Claude's own files.

## Install

```sh
scripts/build-app.sh --install        # builds and starts ~/Applications/Agent Status.app
scripts/install-hooks.sh              # optional, see below; --remove undoes it
```

Requires macOS 14+ and Xcode (Swift 5.10+). `jq` is needed for the hook.

### Phone notifications

1. Install the ntfy app (iOS / Android).
2. Open the menu bar popover → *Telefon i ustawienia* → *Kopiuj*, and subscribe to that URL in ntfy.
3. *Wyślij test*.

The topic is random and stored in `~/.config/agent-status-bar/config.json` (mode 600). Anyone who knows it can read the feed, and messages (session name and summary) go through the public ntfy.sh server unless you set `ntfy.server` to your own instance.

### Why the hook

Claude never records an open permission dialog: the job stays "working" and the process "busy". The hook catches it through `PermissionRequest`. `scripts/install-hooks.sh` adds a small hook (`PermissionRequest`, `Notification`, `UserPromptSubmit`, `PostToolUse(Failure)`, `PermissionDenied`, `Stop`, `SessionEnd`) that writes `~/.agent-status/events/<session>.json`. It backs up `settings.json` first and is idempotent.

### Icon missing on a notched MacBook

macOS hides menu bar items that do not fit beside the notch, and new items start at the left end. The app therefore places its item about 120 pt from the right edge on first launch. Cmd-drag it anywhere afterwards; macOS remembers the place. To reset: `defaults delete dev.lukaszzychal.agent-status "NSStatusItem Preferred Position AgentStatus"`.

## Data sources

| File | Gives |
|---|---|
| `<config>/sessions/<pid>.json` | live processes, busy/idle, name, cwd |
| `<config>/jobs/<id>/state.json` | background jobs: working/blocked/done, detail, result |
| `projects/<project>/<session>/subagents/*.meta.json` | subagents: type, description, finished |
| `projects/<project>/<session>.jsonl` | last assistant message (summary for terminal sessions) |
| `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json` | Claude Desktop sessions: title, status category, detail |
| `~/.agent-status/events/*.json` | permission prompts and working/idle, from the hook |

These are Claude Code internals and may change; every field is optional and unknown states fall back to "working".

## Develop

```sh
swift test                                  # domain tests (AgentStatusCore)
swift run AgentStatus --dump                # print what the app sees, no UI
```

### Demo mode (screenshots and video)

```sh
scripts/build-app.sh
open -n "build/Agent Status.app" --args --demo --demo-backdrop --open-board
```

`--demo` replaces Claude's files with made-up sessions whose story plays out by itself (a session starts waiting after 12 s, is answered at 30 s, another one finishes at 42 s). Nothing is saved and no phone push goes out unless `--demo-ntfy` is given. Extra flags: `--demo-backdrop` (plain background over your windows), `--open-popover`, `--open-board`, `--open-reminders`, `--demo-tour` (popover, then the board after 21 s).

`AgentStatusCore` is pure (mapping, merging accounts, deciding notifications) and fully unit-tested; file reading, ntfy and SwiftUI live in `AgentStatus`.

Built with help from Claude Code.
