#!/bin/bash
# Leaves the installed copy as the only GlassWork that macOS knows about.
#
# Every build and every removed build folder leaves a record behind. With several copies of the
# widget extension on file, the desktop can fail to look it up and draws grey placeholders.
# Usage: scripts/register-app.sh [installed app] [build copy ...]
set -euo pipefail

LSREGISTER="${LSREGISTER:-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister}"
PLUGINKIT="${PLUGINKIT:-pluginkit}"
INSTALLED="${1:-/Applications/GlassWork.app}"
shift || true

# Known copies: the ones given, plus every other GlassWork bundle on file, even if it is gone.
others() {
    printf '%s\n' "$@"
    "$LSREGISTER" -dump 2>/dev/null |
        sed -n 's/^path: *\(.*\/GlassWork\.app\) (0x[0-9a-f]*)$/\1/p'
}

others "$@" | sort -u | while IFS= read -r app; do
    [[ -z "$app" || "$app" == "$INSTALLED" ]] && continue
    extension="$app/Contents/PlugIns/GlassWorkWidgets.appex"
    [[ -d "$extension" ]] && { "$PLUGINKIT" -r "$extension" 2>/dev/null || true; }
    "$LSREGISTER" -u "$app" 2>/dev/null || true
done

"$LSREGISTER" -f -R "$INSTALLED"
"$PLUGINKIT" -a "$INSTALLED/Contents/PlugIns/GlassWorkWidgets.appex" 2>/dev/null || true
