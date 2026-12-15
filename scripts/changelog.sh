#!/usr/bin/env bash
# Print release-note candidates, or extract a reviewed version section.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ "${1:-}" == --section && $# == 2 ]]; then
    awk -v version="$2" '
        /^## / {
            active = (index($0, "## [" version "] - ") == 1)
            if (active) found++
            next
        }
        active { notes = notes $0 ORS }
        END { if (found != 1) exit 1; printf "%s", notes }
    ' CHANGELOG.md
    exit
fi
if (( $# != 0 )); then
    echo "usage: changelog.sh [--section MAJOR.MINOR.PATCH]" >&2
    exit 1
fi

range=HEAD
if tag="$(git describe --tags --abbrev=0 2>/dev/null)"; then
    range="$tag..HEAD"
fi
git log --format=%s --reverse "$range" | awk '
    /^(feat|fix|perf)(\([^)]*\))?!?: / {
        type = $0
        sub(/[:( !].*$/, "", type)
        subject = $0
        sub(/^[^:]*: */, "", subject)
        sub(/ \(#[0-9]+\)$/, "", subject)
        notes[type] = notes[type] "- " subject "\n"
    }
    END {
        types[1] = "feat"; types[2] = "fix"; types[3] = "perf"
        titles[1] = "Added"; titles[2] = "Fixed"; titles[3] = "Changed"
        for (i = 1; i <= 3; i++) {
            if (notes[types[i]] != "") printf "### %s\n\n%s\n", titles[i], notes[types[i]]
        }
    }
'
