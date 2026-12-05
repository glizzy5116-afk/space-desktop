#!/bin/zsh
# Builds Space Desktop.app and installs it in ~/Applications.
set -e
cd "${0:A:h}"
[[ -n "$1" ]] && cp "$1" space.ts
python3 convert.py space.ts space.metal
# Built in a temp folder: iCloud file tags can break signing.
T=$(mktemp -d); APP="$T/Space Desktop.app"; A="$APP/Contents"
mkdir -p "$A/MacOS" "$A/Resources"
swiftc -O -swift-version 5 -o "$A/MacOS/SpaceDesktop" main.swift
cp space.metal "$A/Resources/"
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Space Desktop</string>
<key>CFBundleIdentifier</key><string>io.github.spacedesktop</string>
<key>CFBundleExecutable</key><string>SpaceDesktop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
DEST="$HOME/Applications/Space Desktop.app"
pkill -x SpaceDesktop || true
rm -rf "$DEST"; ditto "$APP" "$DEST"; rm -rf "$T"
echo "Installed: $DEST"
