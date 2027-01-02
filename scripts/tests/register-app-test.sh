#!/bin/bash
# Offline check of register-app.sh: LaunchServices and PlugInKit are stubs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEMP="$(mktemp -d "${TMPDIR:-/tmp}/glasswork-register.XXXXXX")"
trap 'rm -rf "$TEMP"' EXIT
export CALLS="$TEMP/calls"
fail() { echo "register-app-test: $*" >&2; exit 1; }

INSTALLED="$TEMP/Applications/GlassWork.app"
BUILD="$TEMP/build copy/GlassWork.app"
GONE="$TEMP/removed worktree/GlassWork.app"
mkdir -p "$INSTALLED/Contents/PlugIns/GlassWorkWidgets.appex" "$BUILD/Contents/PlugIns/GlassWorkWidgets.appex"

cat > "$TEMP/lsregister" <<SH
#!/bin/bash
echo "lsregister \$*" >> "\$CALLS"
if [[ "\$1" == -dump ]]; then
    echo "path:                       $INSTALLED (0x10)"
    echo "path:                       $INSTALLED/Contents/PlugIns/GlassWorkWidgets.appex (0x14)"
    echo "path:                       $GONE (0x20)"
    echo "path:                       /Applications/Other.app (0x30)"
fi
SH
cat > "$TEMP/pluginkit" <<'SH'
#!/bin/bash
echo "pluginkit $*" >> "$CALLS"
SH
chmod +x "$TEMP/lsregister" "$TEMP/pluginkit"

LSREGISTER="$TEMP/lsregister" PLUGINKIT="$TEMP/pluginkit" \
    "$ROOT/scripts/register-app.sh" "$INSTALLED" "$BUILD"

expect() { grep -qxF -- "$1" "$CALLS" || fail "missing call: $1"; }
refuse() { ! grep -qF -- "$1" "$CALLS" || fail "unexpected call: $1"; }

expect "pluginkit -r $BUILD/Contents/PlugIns/GlassWorkWidgets.appex"
expect "lsregister -u $BUILD"
expect "lsregister -u $GONE"
expect "lsregister -f -R $INSTALLED"
expect "pluginkit -a $INSTALLED/Contents/PlugIns/GlassWorkWidgets.appex"
refuse "-u $INSTALLED"
refuse "-r $INSTALLED"
refuse "Other.app"
[[ "$(tail -2 "$CALLS" | head -1)" == "lsregister -f -R $INSTALLED" ]] || fail "installed copy is not registered last"
echo "register-app-test: ok"
