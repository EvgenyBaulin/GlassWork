#!/bin/sh
# Offline fixtures: git is a stub, and no repository history is changed.
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
fixture="$temp/project with spaces"
mkdir -p "$fixture/Config" "$fixture/scripts" "$temp/bin"
cp "$root/scripts/version.sh" "$root/scripts/changelog.sh" "$fixture/scripts/"
cp "$root/Makefile" "$fixture/"

cat > "$temp/bin/git" <<'SH'
#!/bin/sh
set -eu
printf '%s\n' "$*" >> "$GIT_CALLS"
case "$*" in
    'rev-list --count HEAD')
        [ "${GIT_FAIL_COUNT:-0}" = 0 ] || exit 1
        printf '123\n'
        ;;
    'describe --tags --abbrev=0')
        [ -n "${GIT_TEST_TAG:-}" ] || exit 1
        printf '%s\n' "$GIT_TEST_TAG"
        ;;
    'log --format=%s --reverse HEAD'|'log --format=%s --reverse v1.0.0..HEAD')
        cat "$GIT_SUBJECTS"
        ;;
    *) printf 'Unexpected git command: %s\n' "$*" >&2; exit 1 ;;
esac
SH
chmod +x "$temp/bin/git"
PATH="$temp/bin:$PATH"
GIT_CALLS="$temp/git-calls"
GIT_SUBJECTS="$temp/subjects"
export PATH GIT_CALLS GIT_SUBJECTS
unset GIT_TEST_TAG GIT_FAIL_COUNT
cd "$fixture"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
equal() { [ "$1" = "$2" ] || fail "expected <$2>, got <$1>"; }

reset_fixture() {
    printf '// Shared settings.\nMARKETING_VERSION = %s\nCURRENT_PROJECT_VERSION = 1\n' "$1" > Config/Base.xcconfig
    cat > CHANGELOG.md <<'MD'
# Changelog

## [Unreleased]

### Added

- A useful new feature.

### Fixed

- A visible bug.

## [0.1.0] - 2026-01-01

### Added

- The first version.
MD
}

unchanged_after_failure() {
    cp Config/Base.xcconfig "$temp/config-before"
    cp CHANGELOG.md "$temp/changelog-before"
    if scripts/version.sh "$@" > "$temp/output" 2>&1; then fail "accepted invalid input: $*"; fi
    cmp -s Config/Base.xcconfig "$temp/config-before" || fail "config changed on failure: $*"
    cmp -s CHANGELOG.md "$temp/changelog-before" || fail "changelog changed on failure: $*"
}

reset_fixture 1.2.9
equal "$(make -s version)" "$(printf 'Version: 1.2.9\nBuild: 123')"
equal "$(scripts/version.sh get)" 1.2.9
if GIT_FAIL_COUNT=1 scripts/version.sh > "$temp/output" 2>&1; then fail 'ignored failed build count'; fi

make -s bump PART=patch > /dev/null
equal "$(scripts/version.sh get)" 1.2.10
equal "$(sed -n '3p' Config/Base.xcconfig)" 'CURRENT_PROJECT_VERSION = 1'
equal "$(sed -n '3p' CHANGELOG.md)" '## [Unreleased]'
equal "$(sed -n '5p' CHANGELOG.md)" "## [1.2.10] - $(date +%F)"
equal "$(scripts/changelog.sh --section 1.2.10)" "$(printf '\n### Added\n\n- A useful new feature.\n\n### Fixed\n\n- A visible bug.')"
equal "$(scripts/changelog.sh --section 0.1.0)" "$(printf '\n### Added\n\n- The first version.')"

make -s bump PART=minor > /dev/null
equal "$(scripts/version.sh get)" 1.3.0
# A second bump with no new notes leaves an empty version section.
equal "$(scripts/changelog.sh --section 1.3.0)" ''
make -s bump PART=major > /dev/null
equal "$(scripts/version.sh get)" 2.0.0
make -s bump VERSION=12.34.56 > /dev/null
equal "$(scripts/version.sh get)" 12.34.56

for invalid in '' 1 1.2 1.2.3.4 v1.2.3 01.2.3 1.02.3 1.2.03 1.2.-1 1.2.3-beta '1.2.3 ' 12.34.56 2.0.0 '1.2.3;exit 0'; do
    unchanged_after_failure bump --version "$invalid"
done
unchanged_after_failure bump --part invalid
unchanged_after_failure bump --part ''
unchanged_after_failure bump
unchanged_after_failure bump --part patch extra
unchanged_after_failure bump --version 13.0.0 --part patch
if make -s bump PART=patch VERSION=13.0.0 > "$temp/output" 2>&1; then fail 'accepted both make inputs'; fi
cp Config/Base.xcconfig "$temp/config-before"
cp CHANGELOG.md "$temp/changelog-before"
for invalid in '13.0.0 extra' '13.0.0" extra' '13.0.0; extra'; do
    if make -s bump "VERSION=$invalid" > "$temp/output" 2>&1; then fail "accepted invalid make version: $invalid"; fi
    cmp -s Config/Base.xcconfig "$temp/config-before" || fail 'make changed config on failure'
    cmp -s CHANGELOG.md "$temp/changelog-before" || fail 'make changed changelog on failure'
done

for invalid in '' 1.2 01.2.3 '1.2.3
MARKETING_VERSION = 2.0.0'; do
    reset_fixture "$invalid"
    unchanged_after_failure bump --part patch
    if scripts/version.sh get > "$temp/output" 2>&1; then fail 'accepted invalid current version'; fi
done

reset_fixture 999999999999999999999999.9.9
scripts/version.sh bump --part major > /dev/null
equal "$(scripts/version.sh get)" 1000000000000000000000000.0.0
scripts/version.sh bump --version 1000000000000000000000000.1.0 > /dev/null
equal "$(scripts/version.sh get)" 1000000000000000000000000.1.0

reset_fixture 0.0.9
unchanged_after_failure bump --version 0.1.0
printf '\n## [Unreleased]\n' >> CHANGELOG.md
unchanged_after_failure bump --part patch
reset_fixture 1.0.0
sed '/^## \[Unreleased\]$/d' CHANGELOG.md > "$temp/no-unreleased"
cp "$temp/no-unreleased" CHANGELOG.md
unchanged_after_failure bump --part patch
rm CHANGELOG.md
if scripts/version.sh bump --part patch > "$temp/output" 2>&1; then fail 'accepted missing changelog'; fi
equal "$(scripts/version.sh get)" 1.0.0

reset_fixture 1.0.0
if scripts/changelog.sh --section 9.9.9 > "$temp/output"; then fail 'extracted a missing section'; fi
printf '\n## [0.1.0] - 2026-02-01\n' >> CHANGELOG.md
if scripts/changelog.sh --section 0.1.0 > "$temp/output"; then fail 'extracted duplicate sections'; fi
equal "$(cat "$temp/output")" ''

cat > "$GIT_SUBJECTS" <<'SUBJECTS'
feat: Show downloads in the island (#123)
fix(dock): Keep folders open
perf!: Use less disk space
chore: Bump tools
ci: Check the build
test: Add fixtures
docs: Update instructions
style: Format code
refactor: Move internal types
SUBJECTS
expected=$(printf '### Added\n\n- Show downloads in the island\n\n### Fixed\n\n- Keep folders open\n\n### Changed\n\n- Use less disk space')
equal "$(scripts/changelog.sh)" "$expected"
equal "$(tail -1 "$GIT_CALLS")" 'log --format=%s --reverse HEAD'
equal "$(GIT_TEST_TAG=v1.0.0 scripts/changelog.sh)" "$expected"
equal "$(tail -1 "$GIT_CALLS")" 'log --format=%s --reverse v1.0.0..HEAD'
printf 'chore: Nothing user-facing\n' > "$GIT_SUBJECTS"
equal "$(scripts/changelog.sh)" ''

printf 'Version and changelog tests passed.\n'
