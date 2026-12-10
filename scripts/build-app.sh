#!/usr/bin/env bash
# Builds "Agent Status.app" (menu bar only, no Dock icon) and, with --install, copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Agent Status.app"
VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
# UNIVERSAL=1: one binary for Apple silicon and Intel Macs (used for releases).
BUILD_FLAGS=(-c release --product AgentStatus)
[[ "${UNIVERSAL:-}" == "1" ]] && BUILD_FLAGS+=(--arch arm64 --arch x86_64)
swift build "${BUILD_FLAGS[@]}"
# Ask SwiftPM where it put the binary: the universal output folder differs between toolchains.
BINARY="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)/AgentStatus"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/AgentStatus"
# Screenshots and the video for the help window (captured from --demo, PL and EN).
if [[ -d Resources/Help ]]; then cp -R Resources/Help "$APP/Contents/Resources/Help"; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Agent Status</string>
  <key>CFBundleDisplayName</key><string>Agent Status</string>
  <key>CFBundleIdentifier</key><string>dev.lukaszzychal.agent-status</string>
  <key>CFBundleExecutable</key><string>AgentStatus</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <!-- Polish and English UI; macOS picks one (also per app in System Settings > Language & Region). -->
  <key>CFBundleLocalizations</key><array><string>en</string><string>pl</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Łukasz Zychal · GPL-3.0</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough for local use and for notification permission.
codesign --force --deep --sign - "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  pkill -x AgentStatus 2>/dev/null || true
  rm -rf "$HOME/Applications/Agent Status.app"
  cp -R "$APP" "$HOME/Applications/"
  open "$HOME/Applications/Agent Status.app"
  echo "Installed and started: ~/Applications/Agent Status.app"
fi
