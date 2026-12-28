# Spill

Spill is an open-source compact control tray for macOS. It keeps one visible menu bar trigger and opens a small native panel for useful system state, AI tool state, Caffeine, and focused window controls.

## Current status

This repository currently contains an MVP shell:

- menu bar status item
- generated app icon applied to bundled `.app` builds
- GitHub Release distribution automation
- click-to-toggle floating Spill Bar anchored to the status item
- independent Off, Text, or framed Chart menu bar modes for CPU, memory, and
  optional Network, with one shared layout and active Caffeine state
- CPU, memory, and storage panel rows with compact sparklines
- right-click menu with preferences and app quit actions
- visible panel Close control that hides the panel without quitting Spill
- SwiftUI preferences window
- opt-in Accessibility permission guidance for window controls
- Launch at Login wiring for packaged `.app` builds
- focused-window quick actions for halves, corners, center, maximize, display left/right, and restore
- optional `Control + Option + Space` global shortcut, with window action shortcuts grouped under `Control + Option` and display moves under `Control + Option + Command`
- fixed CPU, memory, and storage panel status rows
- click-to-open status detail popovers with CPU, memory, and Caffeine menu bar visibility toggles
- local AI status strip for Codex, Claude Code, and Antigravity/AGY
- Caffeine with configurable default duration and an opt-in never-ending duration

Spill does not scan, invoke, or pin other apps’ menu bar icons. This applies on
all supported macOS versions. Accessibility (System & App Protection Override on
macOS 27.3 or later) is needed only for optional window
controls; the panel, AI usage, system metrics, and Caffeine work without it.

## Hosted web portal

The hosted account web portal for `https://spill.thdev.app/` lives in the private
`taehwandev/Spill-web` repository. This public repository keeps the open-source
macOS app, local token-metering contracts, installer documents, and privacy
requirements. Browser-delivered web code is not a security boundary; hosted
account reads, device actions, and admin actions must still be enforced by the
server-side Supabase/RLS relay boundary.

## macOS permissions

Spill uses public AppKit and SwiftUI APIs for its own status items and panel.
Window controls use Accessibility (System & App Protection Override on macOS 27.3
or later) only after you choose to use them. Spill does not request Screen
Recording permission or scan other apps' menu bar items.
Existing macOS permission grants are left unchanged when upgrading.

## Requirements

- macOS 26 or newer (macOS 14–25 stays on [26.50.0](https://github.com/taehwandev/Spill/releases/tag/v26.50.0))
- Xcode 26 or newer, or a compatible Swift toolchain

## Run

```bash
swift run Spill
```

Spill runs as a menu bar utility and uses an accessory activation policy, so it does not show a Dock icon. Use the menu bar trigger to open the panel. The panel Close control hides the panel without quitting; to terminate the app, use the menu bar trigger's right-click menu and choose `Quit Spill`.

## Build

```bash
swift build
```

To create a local `.app` bundle:

```bash
cp .env.example .env.local
./scripts/build-app.sh
open .build/Spill.app
```

Use `SPILL_SKIP_ENV_LOCAL=1 ./scripts/build-app.sh` when you need a clean local
development build that ignores an existing `.env.local`.

The bundled app declares `LSUIElement` and also runs without a Dock icon. If the app appears to do nothing after launch, check the menu bar for the Spill trigger.
Private usage upload is an optional token monitoring surface. Production app
bundles can leave `SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED=0` to hide the
login/sync UI and disable upload handlers while local metering continues to
work. A bundle that exposes Sign In and Connect must write safe web and relay
URLs into `Info.plist`. Do not hardcode deployed URLs in source.

Agent-facing details for local app builds, app restarts, release packaging, and
token-metering adapter resource propagation live in
[.agents/build-and-run.md](.agents/build-and-run.md).

During development, avoid rebuilding the `.app` while testing Accessibility permission. macOS can treat a newly rebuilt local app as a new permission target.

### Screen Time and App Limits

macOS Screen Time can block any app with App Limits or Downtime. When a limit is
active, macOS may show a `Time Limit` shield above the blocked app and intercept
normal mouse or keyboard input. Spill cannot and should not bypass that system
control.

For reliable use:

- Install and launch Spill as its own app from `/Applications` or Finder.
- Do not use a blocked terminal, launcher, or browser as the manual test surface.
- If Spill itself is limited, open System Settings > Screen Time and add Spill to
  Always Allowed, or turn off the relevant App Limit.
- If another app is showing the Time Limit shield, clear that shield before
  judging Spill menu bar clicks.

The repository includes `./scripts/verify-status-click-smoke.sh` to verify the
Spill status item click route without relying on manual input from a limited app.

## Distribution

Create local release artifacts:

```bash
./scripts/package-release.sh
```

Local builds automatically read `.env.local` when present. Copy `.env.example`
to `.env.local` and fill telemetry keys before building if analytics should be
enabled in local app, landing page, or installer artifacts. Private usage upload
remains optional and local metering works without login. Bundles that should
support Sign In and Connect should set
`SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED=1` so packaging validates
`SPILL_BUILD_PRIVATE_USAGE_ENVIRONMENT=production`,
and `SPILL_BUILD_PRIVATE_USAGE_WEB_URL`.
Bundles that do not support the web connection can leave the flag at `0`; the
login/sync UI is hidden and the web URL can remain empty.
The GitHub release workflow reads `SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED`
from repository variables and defaults to `0`. Set it to `1` only when the
production web URL is configured. For production at `https://getmoru.com/`,
configure these GitHub Actions repository variables:

- `SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED`: `1`.
- `SPILL_BUILD_PRIVATE_USAGE_WEB_URL`: `https://getmoru.com/`.

The relay endpoint is not a separate build variable. The app derives
`/api/private-usage-relay` from `SPILL_BUILD_PRIVATE_USAGE_WEB_URL`, which keeps
local and release builds tied to the same web origin.
The connection and dashboard paths are `/connect-device` and `/spill/dashboard`.
For existing release configuration, the standard HTTPS `spill.thdev.app` origin
is resolved to `getmoru.com` before deriving these URLs and the relay endpoint.
Custom preview/development origins and runtime override precedence are preserved;
missing configuration still disables the optional connection. Existing device
credentials and encryption keys are retained because the Moru portal reuses the
same hosted receiver and upload protocol.

Spill appends only fixed
connection hints (`source=macos` and `callback_url=spill://private-usage/connect`)
when opening the web connection page; prompts, responses, commands, file paths,
logs, diffs, source content, environment values, and secrets are not added to
the URL or upload payload. A connected device stores its upload credential,
browser key-wrapping secret, and local sealing-key ring in one environment-scoped
Keychain item so macOS should not ask for separate authorization for each secret.

This writes:

- `.build/release-artifacts/Spill-26.20.0-macos.dmg`
- `.build/release-artifacts/Spill-macos.dmg`
- `.build/release-artifacts/update.json`
- `.build/release-artifacts/checksums.txt`

Without Apple credentials these artifacts are ad-hoc signed and useful for local
testing or trusted manual sharing. Official public distribution should use
Developer ID signing and notarization so Gatekeeper can validate the app.

### Installing ad-hoc test releases

Ad-hoc builds are for local validation only. macOS can show an unsigned
downloaded app as damaged and offer to move it to Trash. Official installs use
the signed and notarized `Spill-macos.dmg` asset from the latest GitHub Release.
For trusted local ad-hoc builds, open the generated DMG manually. If macOS
quarantines a local ad-hoc copy in `/Applications`, the manual equivalent is:

```bash
sudo xattr -dr com.apple.quarantine /Applications/Spill.app
open /Applications/Spill.app
```

Developer ID release example:

```bash
SPILL_VERSION=26.21.2 \
SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED=1 \
SPILL_BUILD_PRIVATE_USAGE_ENVIRONMENT=production \
SPILL_BUILD_PRIVATE_USAGE_WEB_URL=https://getmoru.com/ \
SPILL_SIGN_IDENTITY="Developer ID Application: Example Name (TEAMID)" \
./scripts/package-release.sh
```

For local notarization tests, use App Store Connect Team API key auth. The full
local sequence is build, notarize the app bundle, package from that notarized app
without rebuilding, then notarize the packaged DMG artifact. Keep the `.p8` file
outside the repository and pass its ignored path only to the notarization script:

```bash
SPILL_VERSION=26.21.2 \
SPILL_BUILD_PRIVATE_USAGE_FEATURE_ENABLED=1 \
SPILL_BUILD_PRIVATE_USAGE_ENVIRONMENT=production \
SPILL_BUILD_PRIVATE_USAGE_WEB_URL=https://getmoru.com/ \
SPILL_SIGN_IDENTITY="Developer ID Application: Example Name (TEAMID)" \
./scripts/build-app.sh

APPLE_NOTARYTOOL_API_KEY_PATH=/path/to/AuthKey_EXAMPLE.p8 \
APPLE_NOTARYTOOL_API_KEY_ID=EXAMPLE123 \
APPLE_NOTARYTOOL_API_ISSUER=00000000-0000-0000-0000-000000000000 \
./scripts/notarize-release-artifacts.sh --app .build/Spill.app

SPILL_VERSION=26.21.2 \
SPILL_SKIP_BUILD=1 \
SPILL_SIGN_IDENTITY="Developer ID Application: Example Name (TEAMID)" \
./scripts/package-release.sh

APPLE_NOTARYTOOL_API_KEY_PATH=/path/to/AuthKey_EXAMPLE.p8 \
APPLE_NOTARYTOOL_API_KEY_ID=EXAMPLE123 \
APPLE_NOTARYTOOL_API_ISSUER=00000000-0000-0000-0000-000000000000 \
./scripts/notarize-release-artifacts.sh --artifacts .build/release-artifacts
```

Release versions use `ISO-year.ISO-week.release-count` with a two-digit ISO
year, such as `26.20.0`; four-digit years such as `2026.20.0` remain accepted.
The release count starts at `0` each week (`26.20.0`, then `26.20.1`, ...), and the default local version is the current ISO year/week with release count `0`.
`SPILL_BUILD` (`CFBundleVersion`) defaults to the same version on the four-digit
year, so `SPILL_VERSION=26.21.2` uses build `2026.21.2` unless overridden.
Installed apps compare that build number to find Sparkle updates, so it must
keep growing past the last four-digit release (`2026.42.0`). Use `SPILL_VERSION`,
`SPILL_BUILD`, and `SPILL_BUNDLE_ID` to override release metadata.

### GitHub Releases

Push a version tag to create or update a GitHub Release:

```bash
git tag -a v26.20.0 -m "Release 26.20.0"
git push origin v26.20.0
```

The `Release` workflow builds the macOS app, runs the package script, verifies the
bundle and archives, and uploads these assets:

- `Spill-macos.dmg`
- `update.json`
- `appcast.xml`
- `checksums.txt`

The stable `Spill-macos.dmg` asset name is used by the download site, Sparkle
appcast, and the static update manifest. The workflow can also be started
manually from GitHub Actions with a per-week release count. Manual runs compute
the version from the current UTC ISO year/week plus that count. Official
releases use Sparkle for in-app update checks, downloads, and app replacement.
The workflow requires `SPARKLE_PUBLIC_ED_KEY` and `SPARKLE_PRIVATE_ED_KEY` so it
can embed `SUPublicEDKey` and upload `appcast.xml`. The workflow also uploads
`update.json`, a small static manifest used for dashboard update discovery and
as the fallback manual Check for Updates path when Sparkle is not configured in
the app bundle.

Local unsigned test packages can be built without secrets and are ad-hoc signed.
For official GitHub releases, configure the Sparkle secrets below. For Developer
ID signing and notarization, configure the Apple signing secrets as well:

- `MACOS_DEVELOPER_ID_CERTIFICATE_BASE64`: base64-encoded `.p12` certificate.
- `MACOS_DEVELOPER_ID_CERTIFICATE_PASSWORD`: `.p12` import password.
- `MACOS_CODESIGN_IDENTITY`: full Developer ID identity, for example `Developer ID Application: Example Name (TEAMID)`.
- `MACOS_SIGNING_KEYCHAIN_PASSWORD`: optional temporary CI keychain password.
- `APPLE_NOTARYTOOL_API_KEY`: App Store Connect Team API private key `.p8` file contents.
- `APPLE_NOTARYTOOL_API_KEY_ID`: App Store Connect API Key ID.
- `APPLE_NOTARYTOOL_API_ISSUER`: App Store Connect API Issuer ID.
- `SPARKLE_PUBLIC_ED_KEY`: Sparkle public EdDSA key embedded as `SUPublicEDKey`.
- `SPARKLE_PRIVATE_ED_KEY`: Sparkle private EdDSA key used by `generate_appcast`.

These are GitHub Actions secrets because they contain signing material,
passwords, private keys, or values that should not be printed in workflow logs.
Do not paste the values into source files, release notes, or issue comments.

If the Developer ID certificate secrets are present, the workflow signs with that
identity. Notarization uses the App Store Connect API key values in a separate
script step; the `.p8` content is written only to a temporary `mktemp` directory
with private permissions and is removed after the step. When Sparkle is
configured in the app bundle, Check for Updates uses Sparkle's in-app updater
first. Older non-Sparkle builds still fall back to the public `update.json`
manifest and open the DMG externally.

Automatic update checks and installs default to on for release builds and off
for ad-hoc signed development builds, so a published release never replaces a
local build. `scripts/build-app.sh` writes these defaults as Sparkle's
`SUEnableAutomaticChecks` and `SUAutomaticallyUpdate`; set
`SPILL_AUTOMATIC_UPDATES_DEFAULT=1` or `0` to override the default for a bundle.
A user's own choice in Preferences always takes precedence over the default.

Optional telemetry secrets:

- `SPILL_APTABASE_APP_KEY`: optional app analytics key embedded in release app
  bundles.

Optional Sentry crash and hang diagnostics:

- `SPILL_SENTRY_DSN`: public Sentry DSN injected into `Info.plist`. Store it as
  a GitHub Actions secret or repository variable. When absent, Sentry is
  disabled.
- `SENTRY_AUTH_TOKEN`: GitHub Actions secret used only by the release workflow to
  create the Sentry release/deploy record.
- `SENTRY_ORG` and `SENTRY_PROJECT`: GitHub Actions secrets or repository
  variables naming the Sentry organization and project.

Release builds set the Sentry release to `spill@<version>+<git-sha>` and the
Sentry dist to the build number. The GitHub workflow publishes the matching
Sentry Release only when the token, org, project, and app DSN are all configured.
It also uploads the release `Spill.dSYM` so native crash reports can be
symbolicated. Crash and app-hang reports are configured with
`sendDefaultPii=false`, no logs, no session replay, no MetricKit payloads, and no
performance sampling; do not use Sentry for token events, prompts, arbitrary
local file paths, or support logs.

### AI Token Metering Setup

The app's Preferences and AI dashboard offer two setup paths. **Basic metering**
installs exact token collection without work-type or stage labels. **Workflow
setup** copies an instruction that should be run from the directory owning the
workflow when reusable `task_type` and `stage` grouping is desired.

The public installer remains the full workflow-aware setup path. Run it once to
install one shared runtime instruction at `~/.spill/runtime-instruction.md` and
add only a small managed bridge to the user instruction file used by Codex,
Claude Code, and Antigravity/AGY.

```bash
/bin/bash -c "$(curl -fsSL https://spill.thdev.app/token-metering/install.sh)"
```

The installer preserves unrelated user instructions. It does not require users
to copy the full Spill prompt into three different AI tools. Supported runtimes
may read known local usage metadata to collect exact token counts, but Spill
does not store or upload prompts, responses, commands, file paths, logs, source
content, environment values, or secrets.

After installing or repairing the connection, start a new session or restart
any AI tool session that was already running so it loads the updated connection
files.

### Hosted Web And Download Site

The hosted account portal, dashboard, and private-usage receiver are owned by
`taehwandev/moru-web` at `https://getmoru.com/`. The token-metering installer keeps
its existing `spill.thdev.app` setup URL. This repository no longer deploys
GitHub Pages.

The web download flow should link to the latest stable release asset:

- `https://github.com/taehwandev/Spill/releases/latest/download/Spill-macos.dmg`

Public token-metering documents remain in `docs/token-metering/` as the
open-source contract source. `Spill-web` must publish those files and bundled
adapter helpers under `/token-metering/` before release builds point users at the
hosted setup command.

When editing `docs/token-metering/install.sh`, `setup-prompt.md`, or
`runtime-instruction.md` in this repository, also update the mirror files in
`../Spill-web/docs/token-metering/` and
`../Spill-web/web/public/token-metering/`. The web repository has the inverse
check in its token-metering guide so installer, prompt, and public deployment
paths stay synchronized across both repositories.

## Verify

Run deterministic checks:

```bash
python3 .agents/scripts/workflow.py verify
```

Run the bundled app smoke test:

```bash
python3 .agents/scripts/workflow.py runtime-smoke
```

The runtime smoke test builds `.build/Spill.app`, launches the app in `SPILL_SMOKE_TEST` mode, verifies startup readiness, and confirms clean shutdown without opening Preferences or requesting Accessibility permission.

Run the compact panel smoke test:

```bash
python3 .agents/scripts/workflow.py panel-layout-smoke
```

The panel smoke test opens the bundled panel in smoke mode and verifies frame,
content, and key accessibility labels without relying on manual Accessibility
permission setup.

Run the status item click smoke test:

```bash
python3 .agents/scripts/workflow.py status-click-smoke
```

This verifies the menu bar status item click route without relying on manual
input from an app that may be blocked by Screen Time.

## Roadmap

| Phase | Goal | Scope |
| --- | --- | --- |
| 1 | Product reset | Single visible trigger, no spacer dependency, compact tray direction |
| 2 | Panel shell | System, AI, Caffeine, and window action sections |
| 3 | Provider models | Plain model types and provider boundaries |
| 4 | System and AI status | Lightweight local status providers with conservative refresh |
| 5 | Actions | Caffeine and focused-window quick actions |
| 6 | Preferences | Strip toggles, permission diagnostics, launch at login, optional hotkey |
| 7 | Distribution | Signed app bundle, notarization path, releases, contribution guide |

## License

MIT. See [LICENSE](LICENSE).
