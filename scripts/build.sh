#!/bin/bash
# Builds build/Dictate.app. With --install it also replaces /Applications/Dictate.app and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Dictate.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Dictate "$APP/Contents/MacOS/Dictate"
cp engine/worker.py engine/requirements.txt scripts/setup-engine.sh "$APP/Contents/Resources/"
[ -f build/Dictate.icns ] || { swift scripts/icon.swift build/Dictate.iconset && iconutil -c icns build/Dictate.iconset -o build/Dictate.icns; }
cp build/Dictate.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleIdentifier</key><string>com.shawnmichael.dictate</string>
	<key>CFBundleName</key><string>Dictate</string>
	<key>CFBundleExecutable</key><string>Dictate</string>
	<key>CFBundleIconFile</key><string>Dictate</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSUIElement</key><true/>
	<key>NSMicrophoneUsageDescription</key><string>Dictate turns what you say into text, on this Mac.</string>
</dict></plist>
P
# Sign with a real certificate, always the same one: macOS ties the Microphone and Accessibility permissions to it,
# so they survive a rebuild. Its name or fingerprint (security find-identity -v -p codesigning) goes in .signing, which
# is not in git, or in DICTATE_SIGN. Without one the app still works on this Mac, but asks for the permissions again after a rebuild.
SIGN="${DICTATE_SIGN:-}"
[ -n "$SIGN" ] || [ ! -f .signing ] || SIGN="$(tr -d '\n' < .signing)"
[ -n "$SIGN" ] || echo "No certificate in .signing: macOS will ask for the permissions again after each rebuild."
codesign --force --sign "${SIGN:--}" "$APP"
if [ "${1:-}" = "--install" ]; then
	# Ask the running copy to quit and wait until it has, or `open` would only bring the old one forward.
	RUNNING='^/Applications/Dictate.app/Contents/MacOS/Dictate$'
	pkill -f "$RUNNING" || true
	for _ in $(seq 40); do pgrep -f "$RUNNING" >/dev/null || break; sleep 0.1; done
	pgrep -f "$RUNNING" >/dev/null && { echo "Dictate is still running; quit it and try again." >&2; exit 1; }
	rm -rf /Applications/Dictate.app
	ditto "$APP" /Applications/Dictate.app
	open /Applications/Dictate.app
fi
echo "Built $APP"
