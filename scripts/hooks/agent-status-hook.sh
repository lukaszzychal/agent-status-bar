#!/usr/bin/env bash
# Claude Code hook. Claude does not store "waiting for your permission" for interactive sessions,
# so this writes it to ~/.agent-status/events/<session_id>.json for the menu bar app.
#   Notification (permission prompt)            -> needs_input
#   UserPromptSubmit, PostToolUse, Stop, SessionEnd -> clear
# Must never block or fail Claude: every error is swallowed and the exit code is always 0.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
dir="$HOME/.agent-status/events"
input="$(cat)"
command -v jq >/dev/null 2>&1 || exit 0

sid="$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null)"
evt="$(jq -r '.hook_event_name // empty' <<<"$input" 2>/dev/null)"
[[ -z "$sid" || "$sid" == *[!A-Za-z0-9-]* ]] && exit 0   # the id becomes a file name

case "$evt" in
  Notification) kind="needs_input" ;;
  SessionEnd)   rm -f "$dir/$sid.json"; exit 0 ;;
  *)            kind="clear" ;;
esac

mkdir -p "$dir"
tmp="$(mktemp "$dir/.tmp.XXXXXX")" || exit 0
jq -n --arg s "$sid" --arg e "$kind" --arg m "$(jq -r '.message // empty' <<<"$input")" \
  '{sessionId: $s, event: $e, message: $m, at: now}' >"$tmp" 2>/dev/null && mv -f "$tmp" "$dir/$sid.json"
rm -f "$tmp"
exit 0
