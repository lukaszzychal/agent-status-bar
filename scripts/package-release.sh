#!/usr/bin/env bash
# Packs "build/Agent Status.app" (run build-app.sh first) with the hook files into
# dist/AgentStatus-macos.zip plus its SHA-256, the files install.sh downloads.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -d "build/Agent Status.app" ]] || { echo "Run scripts/build-app.sh first." >&2; exit 1; }
rm -rf dist
stage=dist/AgentStatus
mkdir -p "$stage/scripts/hooks"
ditto "build/Agent Status.app" "$stage/Agent Status.app"
cp scripts/install-hooks.sh "$stage/scripts/"
cp scripts/hooks/agent-status-hook.sh "$stage/scripts/hooks/"
cp LICENSE NOTICE "$stage/"
ditto -c -k --norsrc --noextattr --keepParent "$stage" dist/AgentStatus-macos.zip
(cd dist && shasum -a 256 AgentStatus-macos.zip >AgentStatus-macos.zip.sha256)
rm -rf "$stage"
echo "Packed: dist/AgentStatus-macos.zip"
