#!/usr/bin/env bash
# Installs or updates Agent Status (macOS menu bar app) from the GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/lukaszzychal/agent-status-bar/main/install.sh | bash
# Settings through the environment:
#   AGENT_STATUS_VERSION=v0.3.0   a given release instead of the latest
#   AGENT_STATUS_HOOKS=yes|no     answer the hook question up front (needed without a terminal)
#   AGENT_STATUS_ZIP=/path.zip    install a local package (for testing a build)
set -euo pipefail

REPO="lukaszzychal/agent-status-bar"
APP_DIR="$HOME/Applications"
APP="$APP_DIR/Agent Status.app"
ASSET="AgentStatus-macos.zip"

say() { printf '%s\n' "$*"; }
die() { printf 'Agent Status: %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || die "this app runs on macOS only."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 14 )) || die "macOS 14 (Sonoma) or newer is needed, this Mac has $(sw_vers -productVersion)."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [[ -n "${AGENT_STATUS_ZIP:-}" ]]; then
  cp "$AGENT_STATUS_ZIP" "$tmp/$ASSET"
else
  version="${AGENT_STATUS_VERSION:-latest}"
  if [[ "$version" == "latest" ]]; then
    base="https://github.com/$REPO/releases/latest/download"
  else
    base="https://github.com/$REPO/releases/download/$version"
  fi
  say "Downloading Agent Status ($version)…"
  curl -fsSL "$base/$ASSET" -o "$tmp/$ASSET" || die "download failed: $base/$ASSET"
  curl -fsSL "$base/$ASSET.sha256" -o "$tmp/$ASSET.sha256" || die "checksum download failed."
  expected="$(awk '{print $1}' "$tmp/$ASSET.sha256")"
  actual="$(shasum -a 256 "$tmp/$ASSET" | awk '{print $1}')"
  [[ "$expected" == "$actual" ]] || die "checksum mismatch, the download is damaged; nothing was installed."
fi

ditto -x -k "$tmp/$ASSET" "$tmp/unpacked"
package="$tmp/unpacked/AgentStatus"
[[ -d "$package/Agent Status.app" ]] || die "unexpected package layout; nothing was installed."

# Replace a running copy: the app allows one instance only.
pkill -x AgentStatus 2>/dev/null && sleep 1 || true
mkdir -p "$APP_DIR"
rm -rf "$APP"
ditto "$package/Agent Status.app" "$APP"
installed="$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "?")"
say "Installed Agent Status $installed in $APP"

# The hook changes Claude Code's settings.json, so it is only added when the author agrees.
answer="${AGENT_STATUS_HOOKS:-}"
if [[ -z "$answer" ]]; then
  if [[ -r /dev/tty ]] && { : </dev/tty; } 2>/dev/null; then
    say ""
    say "Optional: a Claude Code hook lets the app see permission prompts (\"waiting for you\")."
    say "It adds entries to ~/.claude/settings.json and keeps a backup next to it."
    printf 'Install the hook now? [y/N] '
    read -r answer </dev/tty || answer=""
  fi
fi
case "$answer" in
  y|Y|yes|YES|t|T|tak)
    command -v jq >/dev/null || die "the hook installer needs jq (brew install jq); the app itself is installed."
    bash "$package/scripts/install-hooks.sh"
    ;;
  *)
    say "Hook skipped. To add it later, run the installer again with AGENT_STATUS_HOOKS=yes."
    ;;
esac

open "$APP"
say "Agent Status runs in the menu bar. Help: click the icon, then \"Help\"."
