#!/usr/bin/env bash
# Builds a versioned DMG in build/Release: Developer ID signed and notarized, or, with --personal,
# signed with the "Apple Development" certificate of a free Personal Team and not notarized.
#
#   release.sh                 archive, export, notarize, staple, make and notarize the DMG
#   release.sh --no-notarize   the same without sending anything to Apple (for a local check)
#   release.sh --publish       also tag and publish on GitHub, from a clean, up-to-date main
#   release.sh --publish --draft   publish a draft release
#   release.sh --personal      build, make the DMG, release notes and the signed update feed
#   release.sh --personal --publish [--draft]   the same, then tag and publish on GitHub
#
# --no-publish states the default: nothing is tagged or uploaded.
#
# --personal needs DEVELOPMENT_TEAM in Config/Local.xcconfig, an "Apple Development" certificate of
# that team and the Sparkle key: its public half in GW_SPARKLE_PUBLIC_KEY (Config/Base.xcconfig), its
# private half in the login keychain. Without the key a local run stops before the update feed.
#
# The notarized release needs a paid team in Config/Local.xcconfig, a "Developer ID Application"
# certificate in the login keychain and, for notarization, a notarytool keychain profile:
#   xcrun notarytool store-credentials glasswork-notary --apple-id <id> --team-id <team>
# The profile name can be changed with GW_NOTARY_PROFILE.
# Network protection is left out for now: a Developer ID network filter needs the
# content-filter-provider-systemextension entitlement and Developer ID profiles made by hand.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

NOTARIZE=1
PUBLISH=0
NO_PUBLISH=0
DRAFT=0
PERSONAL=0
GH_FLAGS=(--verify-tag)

fail() { echo "release: $*" >&2; exit 1; }

for arg in "$@"; do
    case "$arg" in
        --no-notarize) NOTARIZE=0 ;;
        --publish) PUBLISH=1 ;;
        --no-publish) NO_PUBLISH=1 ;;
        --draft) DRAFT=1 ;;
        --personal) PERSONAL=1 ;;
        *) fail "unknown option: $arg (use --personal, --publish, --no-publish, --draft or --no-notarize)" ;;
    esac
done
(( ! PUBLISH || ! NO_PUBLISH )) || fail "--publish and --no-publish exclude each other"
(( ! PUBLISH || NOTARIZE || PERSONAL )) || fail "--publish requires notarization"
(( PUBLISH || ! DRAFT )) || fail "--draft requires --publish"
if (( PERSONAL )); then NOTARIZE=0; fi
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

check_app() {
    codesign --verify --deep --strict "$APP"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" == "$VERSION" ]] \
        || fail "exported app version does not match $VERSION"
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" == "$BUILD" ]] \
        || fail "exported app build does not match $BUILD"
}

make_dmg() {
    local stage="$OUT/dmg"
    echo "release: making the disk image"
    mkdir -p "$stage"
    ditto "$APP" "$stage/GlassWork.app"
    ln -s /Applications "$stage/Applications"
    hdiutil create -quiet -volname GlassWork -srcfolder "$stage" -format UDZO -ov "$DMG"
}

write_checksum() {
    (
        cd "$OUT"
        shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256"
    )
    echo "release: $DMG"
}

public_key() {
    /usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$APP/Contents/Info.plist" 2>/dev/null || true
}

tag_and_publish() {
    git tag -a "$TAG" "$REVISION" -m "GlassWork $VERSION"
    TAG_CREATED=1
    git push origin "refs/tags/$TAG"
    create_release
}

sparkle_key_help() {
    local tools="$OUT/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin"
    cat <<HELP
release: stopped before signing the update feed: $1.
  1. Create the key once (it stays in your login keychain and prints the public key):
       $tools/generate_keys
     If the key already exists, "generate_keys -p" prints the public key again.
  2. Put the PUBLIC key into Config/Base.xcconfig (it is safe to commit):
       GW_SPARKLE_PUBLIC_KEY = <public key>
     A GW_SPARKLE_PUBLIC_KEY line in Config/Local.xcconfig overrides it.
  3. Run this script again.
HELP
}

sign_code() {
    codesign --force --sign "$SIGNER" --options runtime "$@"
}

# Xcode resolves the app's packages (Sparkle among them) into the local package's lockfile, and the package's own
# `swift test` writes it back. Keep the committed file so the second clean-tree check before publishing passes.
restore_package_lockfile() {
    git checkout --quiet -- Packages/GlassWorkKit/Package.resolved
}

# A free Personal Team: no archive export, no provisioning profile, no notarization.
release_personal() {
    local derived="$OUT/DerivedData" details sparkle missing=""

    echo "release: building"
    xcodebuild -project GlassWork.xcodeproj -scheme GlassWork -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
        MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
        GW_NETGUARD=NO CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
        -allowProvisioningUpdates -quiet build
    restore_package_lockfile
    mkdir -p "$EXPORT"
    ditto "$derived/Build/Products/Release/GlassWork.app" "$APP"

    details="$(codesign -dvv "$APP" 2>&1)"
    grep -q '^Authority=Apple Development:' <<< "$details" \
        || fail "the app is not signed with an Apple Development certificate"
    grep -qx "TeamIdentifier=$TEAM" <<< "$details" || fail "the app is not signed by team $TEAM"
    [[ -z "$(find "$APP" -name embedded.provisionprofile)" ]] \
        || fail "a provisioning profile is embedded: the app would only run on registered Macs"

    # Several certificates can share one name, so sign by the hash of the one Xcode used.
    codesign -d --extract-certificates="$OUT/certificate" "$APP" 2>/dev/null
    SIGNER="$(shasum -a 1 "$OUT/certificate0" | cut -d ' ' -f 1)"
    # Without an archive export Sparkle's helpers keep their own signature; sign them inside out.
    sparkle="$APP/Contents/Frameworks/Sparkle.framework"
    sign_code "$sparkle/Versions/B/XPCServices/Installer.xpc"
    sign_code --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
    sign_code "$sparkle/Versions/B/Autoupdate"
    sign_code "$sparkle/Versions/B/Updater.app"
    sign_code "$sparkle"
    sign_code --preserve-metadata=identifier,entitlements "$APP"
    check_app

    make_dmg
    write_checksum
    scripts/changelog.sh --section "$VERSION" > "$NOTES" \
        || fail "CHANGELOG.md needs exactly one section for $VERSION"

    # Only asks whether the keychain item exists; the key itself is never read here.
    if [[ -z "$(public_key)" ]]; then
        missing="the app has no public key (GW_SPARKLE_PUBLIC_KEY is empty)"
    elif ! security find-generic-password -s "https://sparkle-project.org" -a ed25519 >/dev/null 2>&1; then
        missing="there is no Sparkle private key in the keychain"
    fi
    if [[ -n "$missing" ]]; then
        sparkle_key_help "$missing"
        (( ! PUBLISH )) || fail "nothing was tagged or published"
        return 0
    fi
    scripts/appcast.sh "$DMG" "$VERSION" "$BUILD" "$NOTES" "$APPCAST"

    if (( PUBLISH )); then
        publish_checks
        tag_and_publish
    fi
}

if (( PUBLISH )); then
    publish_checks
    gh auth status --hostname github.com
fi

TEAM="$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' Config/Local.xcconfig 2>/dev/null | head -1 || true)"
[[ -n "$TEAM" ]] || fail "set DEVELOPMENT_TEAM in Config/Local.xcconfig"
if (( PERSONAL )); then
    rm -rf "$OUT"
    mkdir -p "$OUT"
    xcodegen generate --quiet
    release_personal
    exit 0
fi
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
restore_package_lockfile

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
check_app

if (( NOTARIZE )); then
    echo "release: notarizing the app"
    ditto -c -k --keepParent "$APP" "$OUT/GlassWork.zip"
    notarize "$OUT/GlassWork.zip"
    xcrun stapler staple "$APP"
fi

make_dmg
codesign --sign "$SIGNER" --timestamp "$DMG"

if (( NOTARIZE )); then
    echo "release: notarizing the disk image"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
fi

write_checksum

if (( PUBLISH )); then
    publish_checks
    scripts/changelog.sh --section "$VERSION" > "$NOTES"
    # The update feed is signed before the tag exists, so a missing key stops the release early.
    [[ -n "$(public_key)" ]] \
        || fail "the app has no SUPublicEDKey; set GW_SPARKLE_PUBLIC_KEY in Config/Local.xcconfig"
    scripts/appcast.sh "$DMG" "$VERSION" "$BUILD" "$NOTES" "$APPCAST"
    tag_and_publish
fi
