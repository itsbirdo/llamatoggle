#!/bin/zsh
# Builds LlamaToggle.app and installs it into ~/Applications.
set -euo pipefail
cd "${0:A:h}"

APP=build/LlamaToggle.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/LlamaToggle" -framework AppKit

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>LlamaToggle</string>
  <key>CFBundleIdentifier</key><string>local.llamatoggle</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>LlamaToggle</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"

# SIGTERM makes a running copy quit cleanly (and stop its server); wait for it to exit.
if pkill -x LlamaToggle 2>/dev/null; then
  for _ in {1..30}; do pgrep -x LlamaToggle >/dev/null || break; sleep 0.5; done
fi

mkdir -p ~/Applications
rm -rf ~/Applications/LlamaToggle.app
cp -R "$APP" ~/Applications/
echo "Installed ~/Applications/LlamaToggle.app"
