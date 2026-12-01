# Developing EtherDot

**Type:** application (macOS menu bar app). No server deployment: releases are GitHub Releases with a
DMG, a Sparkle appcast and a Homebrew cask.

For users, see the [README](../README.md). Performance design and budgets are in
[PERFORMANCE.md](PERFORMANCE.md).

## Building from source

You need macOS 13 or later with Xcode 16 or later, or just the Xcode Command Line Tools.

```bash
git clone https://github.com/tfig-dev/EtherDot.git
cd EtherDot
./scripts/test.sh          # unit tests
./scripts/build-app.sh     # builds build/EtherDot.app (universal, release configuration)
./scripts/perf.sh          # idle CPU and refreshes of the built app, against the CI budget
open build/EtherDot.app
```

Optional extras:

```bash
ARCHS=arm64 ./scripts/build-app.sh   # faster, single-architecture build
brew install create-dmg && ./scripts/make-dmg.sh   # dist/EtherDot-<version>.dmg
swift run IconGenerator .            # regenerate the app icon, menu bar icons and DMG background
./scripts/self-check.sh --demo       # debug build drives its own menu and Settings, writes snapshots
./scripts/self-check.sh --screenshots   # same, and refreshes the README screenshots
```

## Project layout

| Path | What it is |
| --- | --- |
| `Sources/EtherDotCore` | Pure logic (connection state, icon priority, labels, popover placement) and the icon artwork |
| `Sources/EtherDot` | The app: network monitoring, menu, hover popover, Settings window, Sparkle, launch at login |
| `Sources/IconGenerator` | Renders `Assets/` (AppIcon asset catalog, `.icns`, menu bar template) and the DMG background |
| `Tests/EtherDotCoreTests` | Unit tests |
| `Support/` | `Info.plist` template and entitlements |
| `scripts/` | Build, test, performance, self-check, DMG and cask scripts used locally and by CI |
| `Casks/etherdot.rb` | Homebrew cask |
| `VERSION` | The version number, in one place |
| `CHANGELOG.md`, `ROADMAP.md`, `docs/` | Release history, planned work, this guide and performance notes |

## Making a release

The version lives in the `VERSION` file and nowhere else. Releases follow
[semantic versioning](https://semver.org).

1. Change `VERSION` (for example to `1.3.0`), add the changes to `CHANGELOG.md`, commit and push to `main`.
2. Tag and push:

   ```bash
   git tag v1.3.0 && git push origin v1.3.0
   ```

3. The **Release** workflow then runs the tests, builds the universal app, checks the idle performance
   budget, signs it (Developer ID and notarization when configured, otherwise the self-signed
   certificate), packages the DMG, generates and signs the Sparkle appcast, publishes a GitHub Release
   with auto-generated notes, and updates the Homebrew cask.

The tag must match `VERSION`; the workflow stops if it does not.

## Secrets

All signing material lives in **GitHub › Settings › Secrets and variables › Actions**, never in the repository.

| Secret | Needed for | Where it comes from |
| --- | --- | --- |
| `SPARKLE_PRIVATE_KEY` | Signed appcast (in-app updates) | `generate_keys --account EtherDot -x key.txt` from Sparkle, paste the file's contents |
| `MACOS_CERTIFICATE_P12` | Developer ID signing | Base64 of the exported "Developer ID Application" certificate (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_CERTIFICATE_PASSWORD` | Developer ID signing | The password chosen when exporting the `.p12` |
| `APPSTORE_API_KEY_P8` | Notarization | Contents of the App Store Connect API key file `AuthKey_XXXXXXXXXX.p8` |
| `APPSTORE_API_KEY_ID` | Notarization | The key's ID in App Store Connect |
| `APPSTORE_API_ISSUER_ID` | Notarization | The Issuer ID shown above the keys list |

Without Developer ID, releases are signed with a self-signed certificate:

| Secret | Needed for | Where it comes from |
| --- | --- | --- |
| `SELF_SIGNED_CERT_P12` | Stable code identity, so macOS keeps the Location permission across updates | Base64 of the "EtherDot Self-Signed" certificate exported as `.p12` (it is in the maintainer's login keychain) |
| `SELF_SIGNED_CERT_PASSWORD` | The same | The password chosen when exporting that `.p12` |

Developer ID takes priority when its secrets are set. Only `SPARKLE_PRIVATE_KEY` is strictly needed for
a release. Without the certificate secrets the pipeline still publishes a DMG (self-signed, or ad-hoc if that certificate is missing too); without the
Sparkle key it publishes the DMG but no appcast.
