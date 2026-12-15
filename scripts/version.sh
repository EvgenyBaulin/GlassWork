#!/usr/bin/env bash
# Read or bump the version shared by every target.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail() { echo "version: $*" >&2; exit 1; }

validate() {
    [[ "$1" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] \
        || fail "expected MAJOR.MINOR.PATCH without leading zeros: $1"
}

read_version() {
    local value
    value="$(sed -n 's/^[[:space:]]*MARKETING_VERSION[[:space:]]*=[[:space:]]*//p' Config/Base.xcconfig)"
    validate "$value"
    printf '%s\n' "$value"
}

# Increment one decimal component without a machine integer limit.
increment() {
    local value="$1" zeros="" digit
    while [[ "$value" == *9 ]]; do
        zeros="${zeros}0"
        value="${value%?}"
    done
    if [[ -z "$value" ]]; then printf '1%s\n' "$zeros"; return; fi
    digit="${value: -1}"
    printf '%s%s%s\n' "${value%?}" "$((digit + 1))" "$zeros"
}

bump_version() {
    local major minor patch
    IFS=. read -r major minor patch <<< "$1"
    case "$2" in
        patch) printf '%s.%s.%s\n' "$major" "$minor" "$(increment "$patch")" ;;
        minor) printf '%s.%s.0\n' "$major" "$(increment "$minor")" ;;
        major) printf '%s.0.0\n' "$(increment "$major")" ;;
        *) fail "PART must be patch, minor or major" ;;
    esac
}

is_newer() {
    local next current index
    local LC_ALL=C
    IFS=. read -r -a next <<< "$1"
    IFS=. read -r -a current <<< "$2"
    for index in 0 1 2; do
        if (( ${#next[index]} != ${#current[index]} )); then
            (( ${#next[index]} > ${#current[index]} )); return
        fi
        if [[ "${next[index]}" != "${current[index]}" ]]; then
            [[ "${next[index]}" > "${current[index]}" ]]; return
        fi
    done
    return 1
}

roll_changelog() {
    local next="$1" today="$2"
    awk -v version="$next" -v today="$today" '
        /^## / {
            if ($0 == "## [Unreleased]") {
                unreleased++
                print "## [Unreleased]\n\n## [" version "] - " today
                next
            }
            if ($0 == "## [" version "]" || index($0, "## [" version "] - ") == 1) duplicate++
        }
        { print }
        END { if (unreleased != 1 || duplicate) exit 1 }
    ' CHANGELOG.md
}

command="${1:-show}"
(( $# == 0 )) || shift
case "$command" in
    show|get)
        (( $# == 0 )) || fail "usage: version.sh [show|get]"
        version="$(read_version)"
        if [[ "$command" == get ]]; then
            printf '%s\n' "$version"
        else
            build="$(git rev-list --count HEAD)"
            printf 'Version: %s\nBuild: %s\n' "$version" "$build"
        fi
        ;;
    bump)
        (( $# == 2 )) || fail "usage: version.sh bump --part patch|minor|major | --version MAJOR.MINOR.PATCH"
        current="$(read_version)"
        case "$1" in
            --part) version="$(bump_version "$current" "$2")" ;;
            --version) version="$2" ;;
            *) fail "use --part or --version" ;;
        esac
        validate "$version"
        is_newer "$version" "$current" || fail "new version must be greater than $current"
        [[ -f CHANGELOG.md ]] || fail "CHANGELOG.md is missing"
        temp="$(mktemp -d)"
        trap 'rm -rf "$temp"' EXIT
        roll_changelog "$version" "$(date +%F)" > "$temp/changelog" \
            || fail "need exactly one ## [Unreleased] and no existing section for $version"
        sed "s/^\([[:space:]]*MARKETING_VERSION[[:space:]]*=[[:space:]]*\).*/\1$version/" \
            Config/Base.xcconfig > "$temp/config"
        cat "$temp/config" > Config/Base.xcconfig
        cat "$temp/changelog" > CHANGELOG.md
        printf 'Version: %s -> %s\n' "$current" "$version"
        ;;
    *) fail "usage: version.sh [show|get|bump --part patch|minor|major|bump --version MAJOR.MINOR.PATCH]" ;;
esac
