# Updates

GlassWork checks the latest release's `appcast.xml` with Sparkle once a day. Users can
turn automatic checks off in Settings → General or choose Check for Updates… from
either app menu. Sparkle verifies the downloaded disk image with the public key in
the app before offering installation. Automatic downloads are not enabled by default.

Builds without a public key show updates as unavailable and never start the updater.
Builds with `GW_NETGUARD = YES` use the existing local build updater instead, even
when a public key is configured. Sparkle compares the feed's `sparkle:version` with
`CFBundleVersion` (the commit count), so an equal or older build is not offered.
Release and local builds must keep using the same increasing build-number sequence.

## One-time signing setup

Resolve the package with `make build-unsigned`. Locate `generate_keys` and `sign_update`
in the resolved Sparkle artifacts under `build/DerivedData/SourcePackages`, or download
the matching [Sparkle release tools](https://github.com/sparkle-project/Sparkle/releases)
if the package does not include them. Set the tools directory and run once:

```sh
SPARKLE_BIN=/absolute/path/to/Sparkle/bin
"$SPARKLE_BIN/generate_keys"
"$SPARKLE_BIN/generate_keys" -p
```

Put the printed public key into `Config/Base.xcconfig` as `GW_SPARKLE_PUBLIC_KEY = <key>`
and commit it; it is safe to publish. A line in the ignored `Config/Local.xcconfig` overrides it. The private
key stays in the login Keychain. Back it up to encrypted storage with
`"$SPARKLE_BIN/generate_keys" -x /path/to/secure/backup/GlassWork-sparkle.key` under
`umask 077`; losing it prevents signing future updates for existing installations.
Never put that backup in the repository or release assets.

For CI releases, supply the public key from a CI secret as the
`GW_SPARKLE_PUBLIC_KEY` Xcode build setting. The release signing machine also needs
the corresponding private key in its Keychain. Network-filter builds stay on local updates.

## Publishing

Without a paid developer account, `make publish-personal` (`DRAFT=1` for a draft) builds the
app signed with the Apple Development certificate of the team in `Config/Local.xcconfig`,
without network protection and without notarization, signs the update feed and publishes the
release. `make release-personal` does the same without tagging or uploading anything. The
first launch of such a build needs Open Anyway in System Settings → Privacy & Security.

`make publish` signs the notarized DMG with `scripts/appcast.sh`, writes
`build/Release/appcast.xml` and uploads it with the DMG to the GitHub release.
It stops before tagging when the app carries no `SUPublicEDKey`.

The same DMG must be uploaded as `GlassWork-<version>.dmg`. Set
`SIGN_UPDATE=/path/to/Sparkle/bin/sign_update` when automatic discovery cannot find
the tool. The script reads the minimum macOS version from `project.yml` and converts
release-note headings, bullets and paragraphs to escaped HTML. It never exports
the private key. The feed and updater do not alter the local build updater.

Before publishing, verify that the archive/export workflow signs Sparkle's embedded
helpers with the hardened runtime and notarizes the complete app. Test a real
upgrade, relaunch and version rejection using two notarized releases.
