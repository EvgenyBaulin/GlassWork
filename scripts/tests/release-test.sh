#!/bin/bash
# Offline checks of release.sh. Building, signing, the keychain and GitHub are all stubs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEMP="$(mktemp -d "${TMPDIR:-/tmp}/glasswork-release.XXXXXX")"
trap 'rm -rf "$TEMP"' EXIT
FIXTURE="$TEMP/project with spaces"
export CALLS="$TEMP/calls"

fail() { echo "release-test: $*" >&2; exit 1; }

for script in "$ROOT"/scripts/*.sh "$ROOT"/scripts/tests/*-test.sh; do
    case "$(head -1 "$script")" in
        *bash*) bash -n "$script" ;;
        *) sh -n "$script" ;;
    esac
done

mkdir -p "$FIXTURE/scripts" "$FIXTURE/Config" "$TEMP/bin"
cp "$ROOT/scripts/release.sh" "$ROOT/scripts/version.sh" "$ROOT/scripts/changelog.sh" "$FIXTURE/scripts/"
printf 'MARKETING_VERSION = 1.2.3\n' > "$FIXTURE/Config/Base.xcconfig"
printf 'DEVELOPMENT_TEAM = TESTTEAM\n' > "$FIXTURE/Config/Local.xcconfig"
printf '## [1.2.3] - 2026-01-01\n\n- Notes\n' > "$FIXTURE/CHANGELOG.md"
cat > "$FIXTURE/scripts/appcast.sh" <<'SH'
#!/bin/sh
echo "appcast $*" >> "$CALLS"
echo feed > "$5"
SH

# Every outside command records its arguments; the cases below only decide what it answers.
cat > "$TEMP/bin/stub" <<'SH'
#!/bin/bash
name="$(basename "$0")"
echo "$name $*" >> "$CALLS"
case "$name $*" in
    'git rev-list --count HEAD') echo 7 ;;
    'git rev-parse '*) echo abc123 ;;
    'git symbolic-ref '*) echo main ;;
    'git show-ref '*) exit 1 ;;
    'xcodebuild '*)
        derived=""
        while (( $# )); do
            if [[ "$1" == -derivedDataPath ]]; then derived="$2"; fi
            shift
        done
        app="$derived/Build/Products/Release/GlassWork.app"
        mkdir -p "$app/Contents"
        for pair in "CFBundleShortVersionString 1.2.3" "CFBundleVersion 7" "SUPublicEDKey $STUB_PUBLIC_KEY"; do
            /usr/libexec/PlistBuddy -c "Add :${pair%% *} string ${pair#* }" "$app/Contents/Info.plist" >/dev/null
        done
        ;;
    'codesign -dvv '*) printf 'Authority=Apple Development: Test\nTeamIdentifier=TESTTEAM\n' >&2 ;;
    'codesign -d --extract-certificates='*) prefix="${2#*=}"; echo certificate > "${prefix}0" ;;
    'hdiutil '*) echo image > "${!#}" ;;
    'security find-generic-password '*) exit "${STUB_KEYCHAIN:-44}" ;;
esac
SH
chmod +x "$TEMP/bin/stub" "$FIXTURE/scripts/appcast.sh"
for name in git gh xcodegen xcodebuild codesign hdiutil security; do ln -s stub "$TEMP/bin/$name"; done
export PATH="$TEMP/bin:$PATH"

release() {
    : > "$CALLS"
    "$FIXTURE/scripts/release.sh" "$@" > "$TEMP/output" 2>&1
}
expect() { grep -q -- "$1" "$2" || fail "expected \"$1\" in $(basename "$2"): $(cat "$2")"; }
refuse() { if grep -q -- "$1" "$CALLS"; then fail "did not expect \"$1\": $(cat "$CALLS")"; fi; }
rejects() {
    local message="$1"
    shift
    if release "$@"; then fail "accepted: $*"; fi
    expect "$message" "$TEMP/output"
    refuse xcodebuild
}

rejects "unknown option" --unknown
rejects "exclude each other" --personal --publish --no-publish
rejects "requires notarization" --publish --no-notarize
rejects "requires --publish" --personal --draft

# No public key in the app: the image is made, the keychain and the feed are left alone.
STUB_PUBLIC_KEY="" release --personal --no-publish || fail "dry run failed: $(cat "$TEMP/output")"
expect "stopped before signing the update feed: the app has no public key" "$TEMP/output"
expect "generate_keys" "$TEMP/output"
expect "Config/Base.xcconfig" "$TEMP/output"
test -f "$FIXTURE/build/Release/GlassWork-1.2.3.dmg.sha256" || fail "no checksum"
expect "GW_NETGUARD=NO" "$CALLS"
expect "^git checkout --quiet -- Packages/GlassWorkKit/Package.resolved" "$CALLS"
refuse "^security "
refuse "^appcast "
refuse "notarytool"

# A public key without its private half in the keychain.
STUB_PUBLIC_KEY=public release --personal || fail "local run failed: $(cat "$TEMP/output")"
expect "no Sparkle private key" "$TEMP/output"
refuse "^appcast "

# Publishing without the key fails before a tag exists.
if STUB_PUBLIC_KEY=public release --personal --publish; then fail "published without a key"; fi
expect "nothing was tagged or published" "$TEMP/output"
refuse "^git tag"
refuse "^gh release"

STUB_PUBLIC_KEY=public STUB_KEYCHAIN=0 release --personal --no-publish || fail "$(cat "$TEMP/output")"
expect "^appcast " "$CALLS"
refuse "^git tag"
refuse "^gh "

STUB_PUBLIC_KEY=public STUB_KEYCHAIN=0 release --personal --publish --draft || fail "$(cat "$TEMP/output")"
expect "^git tag -a v1.2.3" "$CALLS"
expect "^gh release create v1.2.3 .*appcast.xml .*--draft" "$CALLS"
refuse "find-generic-password.*-w"

echo "release-test: passed"
