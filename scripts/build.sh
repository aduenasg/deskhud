#!/bin/zsh
# Builds DeskHUD and packages build/DeskHUD.app
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DeskHUD"

APP="build/DeskHUD.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DeskHUD"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>DeskHUD</string>
  <key>CFBundleDisplayName</key><string>DeskHUD</string>
  <key>CFBundleIdentifier</key><string>com.deskhud.widget</string>
  <key>CFBundleExecutable</key><string>DeskHUD</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsUsageDescription</key><string>DeskHUD shows your Apple Calendar events in the Calendar widget.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>DeskHUD shows your Apple Calendar events in the Calendar widget.</string>
  <key>NSRemindersUsageDescription</key><string>DeskHUD shows your pending reminders in the Reminders widget and lets you tick them off.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>DeskHUD shows your pending reminders in the Reminders widget and lets you tick them off.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS runs it without complaints
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "✅ App built at $(pwd)/$APP"
