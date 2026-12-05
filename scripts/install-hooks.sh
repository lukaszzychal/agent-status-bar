#!/usr/bin/env bash
# Adds the agent-status hook to a Claude settings.json (default ~/.claude/settings.json, which
# ~/.claude-konto2/settings.json links to). Makes a backup first; running it twice changes nothing.
#   scripts/install-hooks.sh [settings.json]          install
#   scripts/install-hooks.sh --remove [settings.json] uninstall
set -euo pipefail
cd "$(dirname "$0")/.."

remove=false
if [[ "${1:-}" == "--remove" ]]; then remove=true; shift; fi
settings="${1:-$HOME/.claude/settings.json}"
settings="$(cd "$(dirname "$settings")" && pwd -P)/$(basename "$settings")"
[[ -L "$settings" ]] && settings="$(readlink "$settings")"

target="$HOME/.agent-status/agent-status-hook.sh"
mkdir -p "$HOME/.agent-status"
cp scripts/hooks/agent-status-hook.sh "$target"
chmod +x "$target"

[[ -f "$settings" ]] || echo '{}' >"$settings"
cp "$settings" "$settings.bak-agent-status-$(date +%Y%m%d%H%M%S)"

tmp="$(mktemp)"
jq --arg cmd "$target" --argjson remove "$remove" '
  def ours: (.hooks // []) | any(.command == $cmd);
  def strip: map(select(ours | not));
  def entry($matcher): {hooks: [{type: "command", command: $cmd, timeout: 5}]} + (if $matcher then {matcher: $matcher} else {} end);
  .hooks = (.hooks // {})
  | reduce ("PermissionRequest", "Notification", "UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "PermissionDenied", "Stop", "SessionEnd") as $e (.;
      .hooks[$e] = ((.hooks[$e] // []) | strip)
      | if $remove then . else
          .hooks[$e] += [entry(if $e == "Notification" then "permission_prompt|elicitation_dialog" else null end)]
        end
      | if .hooks[$e] == [] then del(.hooks[$e]) else . end)
' "$settings" >"$tmp"
mv "$tmp" "$settings"
echo "$([[ $remove == true ]] && echo Removed || echo Installed) agent-status hooks in $settings (backup next to it)."
