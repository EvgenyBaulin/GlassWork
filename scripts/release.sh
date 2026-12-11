#!/usr/bin/env bash
# Builds a Developer ID signed, notarized GlassWork.dmg in build/Release.
#
#   release.sh                 archive, export, notarize, staple, make and notarize the DMG
#   release.sh --no-notarize   the same without sending anything to Apple (for a local check)
#
# Needs a paid team in Config/Local.xcconfig (DEVELOPMENT_TEAM), a "Developer ID Application"
# certificate in the login keychain and, for notarization, a notarytool keychain profile:
#   xcrun notarytool store-credentials glasswork-notary --apple-id <id> --team-id <team>
# The profile name can be changed with GW_NOTARY_PROFILE.
# Network protection is left out for now: a Developer ID network filter needs the
# content-filter-provider-systemextension entitlement and Developer ID profiles made by hand.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

NOTARIZE=1
[[ "${1:-}" == "--no-notarize" ]] && NOTARIZE=0
PROFILE="${GW_NOTARY_PROFILE:-glasswork-notary}"
OUT="build/Release"
ARCHIVE="$OUT/GlassWork.xcarchive"
EXPORT="$OUT/export"
APP="$EXPORT/GlassWork.app"
DMG="$OUT/GlassWork.dmg"

fail() { echo "release: $*" >&2; exit 1; }

TEAM="$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Config/Local.xcconfig 2>/dev/null | head -1 || true)"
[[ -n "$TEAM" ]] || fail "set DEVELOPMENT_TEAM in Config/Local.xcconfig"
IDENTITY="Developer ID Application"
SIGNER="$(security find-identity -v -p codesigning | sed -n "s/.*\"\($IDENTITY: .*($TEAM)\)\"/\1/p" | head -1)"
[[ -n "$SIGNER" ]] || fail "no \"$IDENTITY\" certificate for team $TEAM in the keychain"
if (( NOTARIZE )); then
    xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
        || fail "no notarytool profile \"$PROFILE\" (see the header of this script) or use --no-notarize"
fi

notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --timeout 30m \
        | tee "$OUT/notary.log"
    grep -q "status: Accepted" "$OUT/notary.log" || fail "notarization was not accepted, see $OUT/notary.log"
}

rm -rf "$OUT"
mkdir -p "$OUT"
xcodegen generate --quiet

echo "release: archiving"
xcodebuild -project GlassWork.xcodeproj -scheme GlassWork -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" \
    CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" \
    GW_NETGUARD=NO \
    -allowProvisioningUpdates -quiet archive

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$TEAM</string>
</dict>
</plist>
PLIST

echo "release: exporting with $IDENTITY"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates -quiet
codesign --verify --deep --strict "$APP"

if (( NOTARIZE )); then
    echo "release: notarizing the app"
    ditto -c -k --keepParent "$APP" "$OUT/GlassWork.zip"
    notarize "$OUT/GlassWork.zip"
    xcrun stapler staple "$APP"
fi

echo "release: making the disk image"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/GlassWork.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname GlassWork -srcfolder "$STAGE" -format UDZO -ov "$DMG"
codesign --sign "$SIGNER" --timestamp "$DMG"

if (( NOTARIZE )); then
    echo "release: notarizing the disk image"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
fi

echo "release: $DMG"
