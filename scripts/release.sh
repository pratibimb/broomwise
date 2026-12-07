#!/bin/bash
# Maintainer release: universal build, signed and notarized with your own Apple Developer account.
# Usage: SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=name ./scripts/release.sh
# Create the profile once with: xcrun notarytool store-credentials <name>
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?set SIGN_IDENTITY}" "${NOTARY_PROFILE:?set NOTARY_PROFILE}"
swift test
UNIVERSAL=1 INSTALL=0 ./build.sh
rm -rf dist && mkdir dist
ditto -c -k --keepParent Broomwise.app dist/Broomwise.zip
xcrun notarytool submit dist/Broomwise.zip --keychain-profile "$NOTARY_PROFILE" --wait | tee dist/notary.txt
grep -q "status: Accepted" dist/notary.txt
xcrun stapler staple Broomwise.app
# Re-zip so the download carries the stapled ticket.
rm dist/Broomwise.zip
ditto -c -k --keepParent Broomwise.app dist/Broomwise.zip
spctl -a -vv Broomwise.app
(cd dist && shasum -a 256 Broomwise.zip > Broomwise.zip.sha256)
