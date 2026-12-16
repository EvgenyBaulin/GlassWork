#!/usr/bin/env bash
# Builds a Developer ID signed, notarized, versioned DMG in build/Release.
#
#   release.sh                 archive, export, notarize, staple, make and notarize the DMG
#   release.sh --no-notarize   the same without sending anything to Apple (for a local check)
#   release.sh --publish       also tag and publish on GitHub, from a clean, up-to-date main
#   release.sh --publish --draft   publish a draft release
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
PUBLISH=0
DRAFT=0
GH_FLAGS=(--verify-tag)

fail() { echo "release: $*" >&2; exit 1; }

for arg in "$@"; do
    case "$arg" in
        --no-notarize) NOTARIZE=0 ;;
        --publish) PUBLISH=1 ;;
        --draft) DRAFT=1 ;;
        *) fail "unknown option: $arg (use --publish, --draft or --no-notarize)" ;;
    esac
done
(( ! PUBLISH || NOTARIZE )) || fail "--publish requires notarization"
(( PUBLISH || ! DRAFT )) || fail "--draft requires --publish"
if (( DRAFT )); then GH_FLAGS+=(--draft); fi

VERSION="$(scripts/version.sh get)"
BUILD="$(git rev-list --count HEAD)"
REVISION="$(git rev-parse HEAD)"
TAG="v$VERSION"
PROFILE="${GW_NOTARY_PROFILE:-glasswork-notary}"
OUT="build/Release"
ARCHIVE="$OUT/GlassWork.xcarchive"
EXPORT="$OUT/export"
APP="$EXPORT/GlassWork.app"
DMG="$OUT/GlassWork-$VERSION.dmg"
NOTES="$OUT/release-notes.md"
APPCAST="$OUT/appcast.xml"
TAG_CREATED=0

publish_checks() {
    local tree status=0 remote_tag
    tree="$(git status --porcelain --untracked-files=normal)" || fail "could not read working tree status"
    [[ -z "$tree" ]] || fail "--publish needs a clean working tree"
    [[ "$(git symbolic-ref --quiet --short HEAD)" == main ]] || fail "--publish is only allowed on main"
    git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse refs/remotes/origin/main)" ]] \
        || fail "main must equal origin/main"
    [[ "$(git rev-parse HEAD)" == "$REVISION" ]] || fail "HEAD changed during the release; start again"
    [[ "$(scripts/version.sh get)" == "$VERSION" ]] || fail "version changed during the release; start again"
    git show-ref --verify --quiet "refs/tags/$TAG" || status=$?
    case "$status" in
        0) fail "local tag $TAG already exists" ;;
        1) ;;
        *) fail "could not check local tag $TAG" ;;
    esac
    remote_tag="$(git ls-remote --tags origin "refs/tags/$TAG")" \
        || fail "could not check remote tag $TAG"
    [[ -z "$remote_tag" ]] || fail "remote tag $TAG already exists"
    scripts/changelog.sh --section "$VERSION" >/dev/null \
        || fail "CHANGELOG.md needs exactly one section for $VERSION"
}

create_release() {
    gh release create "$TAG" "$DMG" "$DMG.sha256" "$APPCAST" \
        --title "GlassWork $VERSION" --notes-file "$NOTES" "${GH_FLAGS[@]}"
}

recovery() {
    local status=$?
    if (( status != 0 && TAG_CREATED )); then
        {
            printf '\nrelease: stopped after creating %s; no tags were removed.\n' "$TAG"
            printf 'Run these commands from the repository root. First check whether GitHub created the release:\n'
            printf '  gh release view %q\n' "$TAG"
            printf 'To finish if the release is absent:\n'
            printf '  git push origin %q\n' "refs/tags/$TAG"
            printf '  gh release create %q %q %q %q --title %q --notes-file %q' \
                "$TAG" "$DMG" "$DMG.sha256" "$APPCAST" "GlassWork $VERSION" "$NOTES"
            printf ' %q' "${GH_FLAGS[@]}"
            printf '\nIf the release exists, finish uploading the assets, replacing partial uploads:\n'
            printf '  gh release upload %q %q %q %q --clobber\n' "$TAG" "$DMG" "$DMG.sha256" "$APPCAST"
            printf 'To undo instead, delete the GitHub release if it exists, then the remote and local tag:\n'
            printf '  gh release delete %q --yes\n' "$TAG"
            printf '  git push origin %q\n' ":refs/tags/$TAG"
            printf '  git tag -d %q\n' "$TAG"
        } >&2
    fi
    return "$status"
}
trap recovery EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if (( PUBLISH )); then
    publish_checks
    gh auth status --hostname github.com
fi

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
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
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
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" == "$VERSION" ]] \
    || fail "exported app version does not match $VERSION"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" == "$BUILD" ]] \
    || fail "exported app build does not match $BUILD"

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

(
    cd "$OUT"
    shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256"
)
echo "release: $DMG"

if (( PUBLISH )); then
    publish_checks
    scripts/changelog.sh --section "$VERSION" > "$NOTES"
    # The update feed is signed before the tag exists, so a missing key stops the release early.
    [[ -n "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist" 2>/dev/null)" ]] \
        || fail "the app has no SUPublicEDKey; set GW_SPARKLE_PUBLIC_KEY in Config/Local.xcconfig"
    scripts/appcast.sh "$DMG" "$VERSION" "$BUILD" "$NOTES" "$APPCAST"
    git tag -a "$TAG" "$REVISION" -m "GlassWork $VERSION"
    TAG_CREATED=1
    git push origin "refs/tags/$TAG"
    create_release
fi
