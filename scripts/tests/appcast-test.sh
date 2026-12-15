#!/bin/bash
# Offline feed and Markdown checks. The signer is always a temporary stub.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/glasswork-appcast.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
export SIGN_UPDATE="$TEST_DIR/sign_update"

cat > "$SIGN_UPDATE" <<'PY'
#!/usr/bin/env python3
import base64
import os
from pathlib import Path
import sys

assert len(sys.argv) == 2
image = Path(sys.argv[1])
assert image.is_absolute() and image.is_file()
mode = os.environ.get("STUB_MODE", "valid")
if mode == "failure":
    sys.exit(1)
if mode == "malformed":
    print("not XML")
    sys.exit(0)
signature = base64.b64encode(bytes(64)).decode()
length = image.stat().st_size + (1 if mode == "wrong-length" else 0)
print(f'sparkle:edSignature="{signature}" length="{length}"')
PY
chmod +x "$SIGN_UPDATE"
printf 'disk image fixture\n' > "$TEST_DIR/release image.dmg"
cat > "$TEST_DIR/notes.md" <<'MARKDOWN'
# New <release> & fixes

First paragraph has "quotes" and 'apostrophes'.
Continued on the next line.

## Changes
- Fix <script>alert("bad")</script>
* Keep A & B
+ Handle ]]> safely
### Third
#### Fourth
##### Fifth
###### Sixth
Another paragraph.
MARKDOWN

# Run away from the repository to check that project.yml is located relative to the script.
cd "$TEST_DIR"
"$ROOT/scripts/appcast.sh" "release image.dmg" 1.2.3 456 notes.md appcast.xml
python3 - "$ROOT" <<'PY'
import base64
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

xml = Path("appcast.xml").read_text()
feed = ET.fromstring(xml)
assert feed.tag == "rss" and feed.attrib["version"] == "2.0"
items = feed.findall("channel/item")
assert len(items) == 1
item = items[0]
ns = {"s": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
assert item.findtext("s:version", namespaces=ns) == "456"
assert item.findtext("s:shortVersionString", namespaces=ns) == "1.2.3"
project = (Path(sys.argv[1]) / "project.yml").read_text()
minimum = re.search(r'deploymentTarget:\s*\n\s+macOS:\s*["\']?(\d+(?:\.\d+)*)', project)[1]
assert item.findtext("s:minimumSystemVersion", namespaces=ns) == minimum
enclosure = item.find("enclosure")
assert enclosure.attrib["url"] == (
    "https://github.com/EvgenyBaulin/GlassWork/releases/download/v1.2.3/GlassWork-1.2.3.dmg"
)
assert int(enclosure.attrib["length"]) == Path("release image.dmg").stat().st_size
assert enclosure.attrib["type"] == "application/octet-stream"
assert base64.b64decode(enclosure.attrib["{" + ns["s"] + "}edSignature"]) == bytes(64)
assert "<![CDATA[" in xml
expected = '''<h1>New &lt;release&gt; &amp; fixes</h1>
<p>First paragraph has &quot;quotes&quot; and &#x27;apostrophes&#x27;. Continued on the next line.</p>
<h2>Changes</h2>
<ul>
<li>Fix &lt;script&gt;alert(&quot;bad&quot;)&lt;/script&gt;</li>
<li>Keep A &amp; B</li>
<li>Handle ]]&gt; safely</li>
</ul>
<h3>Third</h3>
<h4>Fourth</h4>
<h5>Fifth</h5>
<h6>Sixth</h6>
<p>Another paragraph.</p>'''
assert item.findtext("description") == expected
PY

expect_failure() {
    if "$@" >stdout.log 2>stderr.log; then
        echo "appcast-test: expected failure: $*" >&2
        exit 1
    fi
    test -s stderr.log
}

for mode in failure malformed wrong-length; do
    expect_failure env STUB_MODE="$mode" "$ROOT/scripts/appcast.sh" \
        "release image.dmg" 1.2.3 456 notes.md invalid.xml
    test ! -e invalid.xml
done
expect_failure env SIGN_UPDATE="$TEST_DIR/missing" "$ROOT/scripts/appcast.sh" \
    "release image.dmg" 1.2.3 456 notes.md invalid.xml
grep -q 'SIGN_UPDATE must point to an executable' stderr.log
expect_failure "$ROOT/scripts/appcast.sh"
expect_failure "$ROOT/scripts/appcast.sh" "release image.dmg" '1.2.3&bad' 456 notes.md invalid.xml
expect_failure "$ROOT/scripts/appcast.sh" "release image.dmg" 1.2.3 0 notes.md invalid.xml
expect_failure "$ROOT/scripts/appcast.sh" missing.dmg 1.2.3 456 notes.md invalid.xml
expect_failure "$ROOT/scripts/appcast.sh" "release image.dmg" 1.2.3 456 notes.md notes.md

printf '' > empty.md
"$ROOT/scripts/appcast.sh" "release image.dmg" 1.2.4-beta.1 457 empty.md empty.xml
python3 - <<'PY'
import xml.etree.ElementTree as ET
item = ET.parse("empty.xml").find("channel/item")
assert item.findtext("description") == ""
assert item.findtext("{http://www.andymatuschak.org/xml-namespaces/sparkle}shortVersionString") == "1.2.4-beta.1"
PY
echo "appcast-test: passed"
