#!/bin/bash
set -eu
cd "$(dirname "$0")"
dest="Field Trip.app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources"
cp index.html "$dest/Resources/"
cat > "$dest/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FieldTrip</string>
<key>CFBundleIdentifier</key><string>local.flo.fieldtrip</string>
<key>CFBundleName</key><string>Field Trip</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-cache-path "$TMPDIR/fieldtrip-cache" main.swift -o "$dest/MacOS/FieldTrip"
codesign --force --sign - "Field Trip.app"
