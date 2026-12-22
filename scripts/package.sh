#!/bin/bash
# Makes build/Dictate.dmg, the file to send to someone: open it, drag Dictate into Applications.
# To open without a warning on their Mac it must be signed with a "Developer ID Application" certificate and checked by
# Apple (notarized). Once per Mac: create the certificate at developer.apple.com (signed in as the company's
# Account Holder; an Admin can't) and install it with its private key, then save that company's App Store Connect key:
#   xcrun notarytool store-credentials dictate --key AuthKey_X.p8 --key-id X --issuer X
# Without them it still makes the file, for testing, and says so.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
OUT=build/package
rm -rf "$OUT" build/Dictate.dmg
mkdir -p "$OUT"
ditto build/Dictate.app "$OUT/Dictate.app"
ln -s /Applications "$OUT/Applications"
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
if [ -n "$ID" ]; then
	codesign --force --options runtime --timestamp --entitlements scripts/app.entitlements --sign "$ID" "$OUT/Dictate.app"
fi
hdiutil create -quiet -volname Dictate -srcfolder "$OUT" -format UDZO build/Dictate.dmg
if [ -n "$ID" ]; then
	codesign --timestamp --sign "$ID" build/Dictate.dmg
	if ! xcrun notarytool history --keychain-profile dictate >/dev/null 2>&1; then
		echo "NOT READY TO SEND: signed, but not checked by Apple (no working notarytool profile named dictate). File: build/Dictate.dmg"
		exit 0
	fi
	xcrun notarytool submit build/Dictate.dmg --keychain-profile dictate --wait
	xcrun stapler staple build/Dictate.dmg
	spctl -a -t open --context context:primary-signature -v build/Dictate.dmg
	echo "Ready to send: build/Dictate.dmg"
else
	echo "NOT READY TO SEND: no Developer ID certificate on this Mac, so another Mac will block it. File: build/Dictate.dmg"
fi
