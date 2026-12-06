#!/usr/bin/env bash
# Claude Code hook (CLI and Claude Desktop). Claude does not store "waiting for your permission",
# so this writes it to ~/.agent-status/events/<session_id>.json for the menu bar app.
#   PermissionRequest, Notification (permission prompt) -> needs_input
#   UserPromptSubmit -> prompt (the author is active; also means working)
#   PostToolUse(Failure), PermissionDenied -> working
#   Stop -> idle, SessionEnd -> remove the file
# Prints nothing, so it never answers a permission request on the author's behalf.
# Must never block or fail Claude: every error is swallowed and the exit code is always 0.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
dir="$HOME/.agent-status/events"
input="$(cat)"
command -v jq >/dev/null 2>&1 || exit 0

sid="$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null)"
evt="$(jq -r '.hook_event_name // empty' <<<"$input" 2>/dev/null)"
[[ -z "$sid" || "$sid" == *[!A-Za-z0-9-]* ]] && exit 0   # the id becomes a file name

msg="$(jq -r '.message // empty' <<<"$input" 2>/dev/null)"
perm=""   # tool and target of a permission prompt; the app adds "Permission:" in its own language
case "$evt" in
  PermissionRequest)
    kind="needs_input"
    perm="$(jq -r '[.tool_name, (.tool_input | (.command // .file_path // .url // .description // empty))]
                   | map(select(. != null)) | join(": ") | .[0:160]' <<<"$input" 2>/dev/null)" ;;
  Notification) kind="needs_input" ;;
  SessionEnd)   rm -f "$dir/$sid.json"; exit 0 ;;
  Stop)         kind="idle" ;;
  UserPromptSubmit) kind="prompt" ;;
  *)            kind="working" ;;
esac

mkdir -p "$dir"
tmp="$(mktemp "$dir/.tmp.XXXXXX")" || exit 0
jq -n --arg s "$sid" --arg e "$kind" --arg m "$msg" --arg p "$perm" \
  '{sessionId: $s, event: $e, message: $m, at: now} + (if $p == "" then {} else {permission: $p} end)' \
  >"$tmp" 2>/dev/null && mv -f "$tmp" "$dir/$sid.json"
rm -f "$tmp"
exit 0
