#!/bin/bash
# Sign a release disk image and write a single-item Sparkle feed.
set -euo pipefail

if [[ $# -ne 5 ]]; then
    echo "Usage: $0 <dmg> <version> <build> <release-notes-file> <output appcast.xml>" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT" "$@" <<'PY'
import base64
import html
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from urllib.parse import quote


def fail(message):
    sys.exit("appcast: " + message)


def signing_tool(root):
    override = os.environ.get("SIGN_UPDATE")
    if override:
        candidate = Path(override).expanduser()
        if not candidate.is_file() or not os.access(candidate, os.X_OK):
            fail("SIGN_UPDATE must point to an executable sign_update.")
        return candidate.resolve()

    roots = [
        root / "build",
        root / ".build",
        root / "SourcePackages",
        root / "DerivedData",
        Path.home() / "Library/Developer/Xcode/DerivedData",
        Path.home() / "Library/Caches/org.swift.swiftpm/artifacts",
    ]
    for variable in ("DERIVED_DATA_DIR", "SOURCE_PACKAGES_DIR"):
        if os.environ.get(variable):
            roots.insert(0, Path(os.environ[variable]).expanduser())
    for directory in roots:
        candidates = [p for p in directory.glob("**/sign_update")
                      if p.is_file() and os.access(p, os.X_OK)]
        if candidates:
            return max(candidates, key=lambda p: p.stat().st_mtime).resolve()
    fail("sign_update was not found in package artifacts, SourcePackages or DerivedData. "
         "Resolve Sparkle or download its release tools, then set SIGN_UPDATE=/path/to/bin/sign_update.")


def markdown_html(markdown):
    output = []
    paragraph = []
    in_list = False

    def flush_paragraph():
        if paragraph:
            output.append("<p>" + " ".join(paragraph) + "</p>")
            paragraph.clear()

    def close_list():
        nonlocal in_list
        if in_list:
            output.append("</ul>")
            in_list = False

    for line in markdown.splitlines():
        line = line.strip()
        heading = re.fullmatch(r"(#{1,6})\s+(.+)", line)
        bullet = re.fullmatch(r"[-*+]\s+(.+)", line)
        if not line:
            flush_paragraph()
            close_list()
        elif heading:
            flush_paragraph()
            close_list()
            level = len(heading[1])
            output.append(f"<h{level}>{html.escape(heading[2])}</h{level}>")
        elif bullet:
            flush_paragraph()
            if not in_list:
                output.append("<ul>")
                in_list = True
            output.append("<li>" + html.escape(bullet[1]) + "</li>")
        else:
            close_list()
            paragraph.append(html.escape(line))
    flush_paragraph()
    close_list()
    return "\n".join(output)


root, dmg, version, build, notes, output = sys.argv[1:]
root, dmg, notes, output = map(Path, (root, dmg, notes, output))
if not re.fullmatch(r"\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?", version):
    fail("version must be a semantic version such as 0.1.0.")
if not re.fullmatch(r"[1-9]\d*", build):
    fail("build must be a positive commit count.")
if not dmg.is_file() or not notes.is_file():
    fail("the DMG and release notes must be existing files.")
if output.resolve() in (dmg.resolve(), notes.resolve()):
    fail("output must not overwrite the DMG or release notes.")

try:
    project = (root / "project.yml").read_text()
    minimum = re.search(r'deploymentTarget:\s*\n\s+macOS:\s*["\']?(\d+(?:\.\d+)*)', project)
    if minimum is None:
        fail("could not read the macOS deployment target from project.yml.")
    description = markdown_html(notes.read_text(encoding="utf-8"))
    size = dmg.stat().st_size
    tool = signing_tool(root)
    # sign_update reads the private key from the Keychain. Only its public signature is consumed here.
    signed = subprocess.run([str(tool), str(dmg.resolve())], capture_output=True, text=True, check=False)
    if signed.returncode:
        fail("sign_update failed; check that the release signing key is available in the Keychain.")
    try:
        attributes = ET.fromstring(
            '<enclosure xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" '
            + signed.stdout.strip() + '/>'
        ).attrib
        signature = attributes['{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature']
        if len(base64.b64decode(signature, validate=True)) != 64 or int(attributes['length']) != size:
            fail("sign_update returned an invalid signature or a different DMG length.")
    except (ET.ParseError, KeyError, ValueError):
        fail("sign_update returned an invalid signature or length.")

    enclosure_url = (
        "https://github.com/EvgenyBaulin/GlassWork/releases/download/"
        f"v{quote(version, safe='')}/GlassWork-{quote(version, safe='')}.dmg"
    )
    # Split the CDATA terminator defensively, even though HTML escaping also protects it.
    description = description.replace("]]>", "]]]]><![CDATA[>")
    xml = f'''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>GlassWork Updates</title>
    <link>https://github.com/EvgenyBaulin/GlassWork/releases</link>
    <description>GlassWork releases</description>
    <item>
      <title>GlassWork {html.escape(version)}</title>
      <sparkle:version>{html.escape(build)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{minimum[1]}</sparkle:minimumSystemVersion>
      <description><![CDATA[{description}]]></description>
      <enclosure url="{html.escape(enclosure_url, quote=True)}" sparkle:edSignature="{html.escape(signature, quote=True)}" length="{size}" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
'''
    ET.fromstring(xml)
    output.write_text(xml, encoding="utf-8")
except OSError as error:
    fail(str(error))
PY
