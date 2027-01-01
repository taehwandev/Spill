# Spill ARD

Architecture Requirements and Decisions.

## Architectural Goal

Build a compact, native macOS utility that is reliable enough to distribute and extensible enough to add system, AI, app, and window providers.

The architecture must avoid fragile menu bar manipulation and instead treat the Spill Panel as the primary product surface.

## Major Decisions

### ARD-001: No Spacer Architecture

Decision:

Use small functional status items only. Do not create giant or invisible spacer
status items.

Rationale:

Modern macOS can hide or clip status items when space is constrained. Apple documents that status items are not guaranteed to be available at all times. Spacer behavior is therefore not a stable product foundation.

Implications:

- Spill cannot promise to physically move hidden items out from behind the notch.
- Spill must provide value through its panel and providers.

### ARD-001A: Functional Menu Bar Status Surface

Decision:

Use one small horizontal `NSStatusItem` as the default menu bar surface. Compact
icon/value rendering and functional group splitting are independent user
preferences, not automatic defaults.

When split groups are enabled, Spill may create separate small `NSStatusItem`
instances:

1. Main trigger, including optional Caffeine state.
2. System glance values such as CPU, memory, and opt-in Network RX/TX.
3. AI glance values such as local token usage.

The Main trigger is the survival priority and remains the panel entry point.
Caffeine remains part of the main surface. Only compact split mode may render it
as trigger state or a compact badge on the Main trigger instead of a separate
chip in the main item. System and AI values use their own compact status items
only when the user enables split groups.
`MenuBarTriggerIconStyle` owns the Main trigger mark across four monochrome
cats: mochi loaf (`cat_loaf`, default), tail sway seen from behind
(`cat_backview`), big stretch (`cat_stretch`), and paw wash (`cat_paw_wash`).
`MenuBarTriggerIconCatArt` draws them on a `23 × 18 pt` canvas and
`MenuBarTriggerIconRenderer` rasterizes each frame into one template image
(`isTemplate = true`) holding a 1x and a 2x bitmap, cached by style, phase and
height so an unchanged pose reuses one `NSImage`. The 1x bitmap at menu bar size
is pixel fitted: each eye is three whole pixels and other cuts are at least
1.15 px wide. The chip views tint the template with `labelColor`, like the
symbols beside it, and use a `27pt` trigger chip (`46pt` grouped with Caffeine),
so the cat lands on whole points.

`TriggerIconMotion` is one timing shared by all cats: twelve moving poses at
50 ms (0.6s), a thirteenth tick back to the resting pose, then a 15-19s rest, so
the image changes fewer than 47 times a minute. `TriggerIconAnimator` plays the
motion with a repeating frame timer, then invalidates it and waits on a single
one-shot rest timer, so a resting icon has no frame timer and receives no image
assignment. Display sleep and an inactive session cancel both timers and park
the rest pose; the Spill animation setting stops the animator entirely. System
load does not change icon speed or start extra motion. `MenuBarMetricChipView`
and `MenuBarMainTriggerChipView` guard `image !==` before reassigning.

Preferences previews play the same motion through `MenuBarTriggerPreviewClock`
and `MenuBarTriggerPreviewSchedule`, which emits no timeline entries while the
preview rests. Brand lockups use their own `SpillBrandMarkStyle` and keep the
droplet logo.

Settings impact map (`menuBarTriggerIconStyle` and Menu Bar Preferences tab):

- Persistence owner and default/migration behavior: `SpillSettings` owns
  `menuBarTriggerIconStyle` in `UserDefaults`. The default is `cat_loaf`. The
  replaced cats move to successors (`cat_sleeping` → `cat_loaf`, `cat_walking` →
  `cat_stretch`, `cat_peeking` → `cat_paw_wash`, `cat_line` → `cat_backview`).
  Any other stored value (`spill`, `drop_*`, `kitten_*`, `cat`, `liquid`,
  `symbolized_s`, unknown or non-string) resolves to `cat_loaf`. A converted
  value is rewritten at init. Installation
  markers are no longer read. `useSpillAnimation` and clock-area settings are
  unchanged.
- Reading processes: main Spill process only (`PreferencesView` /
  `MenuBarPreferencesSection`, `MenuBarAppearanceObservation`,
  `StatusItemController`). The standalone `Spill - AI Token Metering` helper
  does not read `menuBarTriggerIconStyle`.
- Propagation transport: main-process `@Published` / Combine via
  `MenuBarAppearanceObservation` triggering `StatusItemController.refresh()`.
  No distributed notification, polling loop, extra timer, collector, or network
  sync path is added.
- Refresh/invalidation trigger and expected latency: saving a selection in the
  Menu Bar Preferences gallery publishes immediately on the main run loop and
  updates the live menu bar trigger without restart, reopen, manual refresh, or
  waiting for a system-status tick.
- Surface impact:
  1. Preferences: **affected** — the Menu Bar tab shows one row of four cat
     cards (`MenuBarTriggerIconGallery`) under the live preview
     (`MenuBarLivePreviewStrip`).
  2. Main-process compact Spill Panel (general dashboard): **not applicable** —
     its brand lockup always displays the droplet logo
     (`SpillBrandLockupView(markStyle: .spill)`).
  3. Separate `Spill - AI Token Metering` dashboard helper: **not applicable**
     — does not read or render `menuBarTriggerIconStyle`.
  4. Clock-adjacent menu bar status surface: **affected** — the Main trigger
     renders the chosen cat at the standard trigger width.
  5. Web dashboard, Private Usage Upload, sync payloads, and agent-facing
     summaries: **not applicable** — trigger icon choice is a local-only UI
     preference excluded from token storage, upload payloads, web sync, and
     agent summaries.

Rationale:

macOS does not expose a reliable status item width negotiation API when system
extras such as Now Playing, iPhone, call, microphone, screen sharing, or other
Apple-managed indicators appear. Spill therefore cannot wait for an exact
"space is running out" callback. The default must remain predictable, while
optional split groups let users who prefer survival-priority behavior allow
System and AI values to be moved, hidden, or reordered by macOS/user menu bar
behavior.

Rules:

- The default experience uses one horizontal status item and does not force
  compact icon/value rendering.
- Split groups are opt-in. Compact rendering is opt-in. Either option can be
  enabled independently.
- Caffeine must not create a separate `NSStatusItem`; it is part of the main
  surface.
- The Main trigger opens the Spill Panel. Caffeine details and actions remain
  available through tooltip, menu, or panel UI when compact mode makes the badge
  itself too small for reliable direct interaction.
- System and AI values must share the same provider stores and refresh cadence
  as the Main app state instead of starting independent timers.
- Menu bar labels use `MenuBarStatusTextView`, a read-only `NSView` that draws
  semantic text colors in the current appearance. `NSTextField` control layout
  must stay outside the status-item subtree: multi-display replicant snapshots
  repeatedly entered that appearance-dependent layout even after chart caching.
  Text metrics change only with text/font inputs; drawing and appearance changes
  do not mutate fonts, colors, constraints, or intrinsic size. Chip geometry,
  hit targets, tooltips, and accessibility values remain unchanged. This is a
  menu bar rendering boundary only, with no settings, persistence, timers,
  provider, helper-dashboard, panel, or upload changes.
- `MenuBarStatusSummary` carries formatted text plus semantic graph series to
  AppKit status chips. `SpillSettings` persists a presentation style per
  graph-capable metric and coordinates Off with the existing enabled-item set.
  CPU, memory, and Network can independently select Off, Text, or Chart, while
  Text and Chart are never combined in one chip. CPU and memory use one status
  series; Network uses separate receive and upload series from `SystemStatusStore`.
- When the per-metric style map is absent, settings migrate the legacy global
  `MenuBarStatusPresentationStyle` to CPU, memory, and Network. The enabled-item
  set remains authoritative, so Network stays default-off and an Off/On cycle
  preserves the metric's last Text or Chart selection.
- Horizontal and vertical chip owners reuse the same AppKit chart view. The view
  draws its own frame, background, guide, area fill, traces, and endpoint, but it
  must not sample system state, start timers, or decide whether a metric is enabled.
- Every trigger animation frame makes AppKit snapshot the whole status item again
  for each display, so menu bar text and chart views rasterize only when their
  value, size, scale, or appearance changes and reuse one bitmap per appearance.
  With only Retina displays they hand that bitmap to their layer
  (`wantsUpdateLayer`), so snapshots composite it without calling `draw(_:)`.
  With any display below 2x they draw it for each destination's scale, because
  downsampling a 2x layer bitmap softens 1x text. Animation frame rate and status
  refresh cadence are unchanged by this rule.
- CPU and memory retain fixed unit scaling. Network RX/TX share a recent-peak
  scale inside the renderer so relative traffic shape remains readable without
  changing the accessible current-rate text.
- Network menu bar support is opt-in and default off. Its receive and upload
  traces use distinct styling while tooltips and accessibility labels remain the
  non-color-only source of meaning in Chart mode.
- System and AI status items are optional display surfaces. Hiding them because
  no corresponding value is enabled must not disable the underlying provider.
- Spill cannot rely on macOS preserving item order. Functional items are a
  resilience strategy, not a guarantee that System or AI always appear in a
  precise position.

### ARD-002: Public APIs First

Decision:

Use AppKit, SwiftUI, Accessibility, ServiceManagement, and other public frameworks. Avoid private APIs such as SkyLight/CoreGraphics Services.

Rationale:

Private APIs create maintenance risk, notarization risk, and trust issues for an open-source app.

Allowed:

- Accessibility API for moving active windows.

Disallowed in MVP:

- SkyLight hooks.
- CGS private symbols.
- System Integrity Protection workarounds.
- Injection into other apps.

### ARD-003: Provider-Based Status Model

Decision:

Model UI content as providers that return small status items and actions.

Conceptual interfaces:

```swift
protocol SpillStatusProvider {
    var id: String { get }
    var title: String { get }
    func snapshot() async -> [SpillStatusItem]
}

protocol SpillActionProvider {
    var id: String { get }
    func actions() async -> [SpillAction]
}
```

Initial providers:

- `SystemStatusProvider`
- `AIStatusProvider`
- `WindowActionProvider`

Rationale:

This keeps the panel extensible without turning every feature into a special case.

### ARD-004: Third-Party Menu Bar Actions Removed

Decision:

Remove third-party menu bar discovery, scanning, cached AX item references,
invocation, pinning, app activation fallback, and all associated UI on every
supported macOS version. No version-gated compatibility path remains.

The app shell must not create a scanner/coordinator, subscribe to app/Space
changes for scans, rescan on panel open, or request Accessibility to open the
panel. Panel state and sizing depend only on retained first-party sections.
The MenuBar module owns only Spill's own status items and display geometry.

Settings impact:

- Persistence owner: `SpillSettings` removes scanner cadence, icon selection,
  pinning, and display-mode properties. The shared refresh interval remains
  because it controls system status cadence. Old defaults may remain inert; do not
  reset unrelated settings or attempt to revoke macOS permission grants.
- Reading processes: the main app no longer consumes those keys; the token
  dashboard helper has no scanner or pinning dependency.
- Propagation: no replacement IPC, distributed notification, polling, timer,
  collector, or network path is added for removed settings.
- Refresh and latency: removed controls disappear in the new app build at launch.
  Existing system/AI refresh and cross-process settings bridges remain unchanged.
- Affected surfaces: Preferences, onboarding, compact panel, and app-shell scan
  lifecycle. Spill's own clock-adjacent AI/System status and panel toggle remain.
- Not applicable: token dashboard contents, web dashboard, Private Usage Upload,
  sync payloads, and agent summaries; no token data or token visibility setting
  changes are involved.

Verification must cover launching/opening/refreshing without permission,
absence of scanner code and menu action UI, inert legacy defaults, retained
window-action permission handling, and unchanged AI/system/Caffeine surfaces.

### ARD-005: Compact Panel Composition

Decision:

The panel is a compact composition of strips and action groups, not a page-like dashboard.

Panel sections:

1. Status Strip
2. AI Strip
3. Window Actions
4. Caffeine controls

Constraints:

- Default height target: 120-180px.
- Avoid nested cards.
- Use grouped pills and icon buttons.
- Prefer icons and concise labels.
- The root `NSVisualEffectView` owns a same-size public AppKit mask image with
  the panel's continuous 22-point rounded outline. Layer corner radius remains
  the border/compositing contract, while the effect mask clips
  `behindWindow` material itself so rectangular translucency cannot survive in
  the outer corners. The mask is regenerated when the content bounds change.

Compact panel layout and interaction ownership:

- The compact AI section renders its header and token summary only.
  Per-tool agent cards remain in the separate AI dashboard; panel sizing must
  not reserve absent card rows.
- `PanelStore` owns derived status-module and preview inputs. The panel
  controller observes that state once and coalesces resize requests on the
  next main-queue turn so published values have settled before measurement.
- Both local and global outside-click monitors exclude the current status-item
  screen frames. Mouse-down must not dismiss before the same button toggles on
  mouse-up; queued dismissals are invalidated when monitoring restarts.
- Each show/hide transition invalidates older animation completions. A pending
  hide must never order out a subsequently reopened panel. Cancelled refresh
  tasks must not restart collection after a newer transition.
- These changes affect only the main-process compact panel. Preferences remains
  the visibility-setting writer; the existing dashboard helper, menu-bar glance,
  shared settings notification bridge, uploads and token event schema are unchanged.
- Verification: panel layout tests, reopen regression, and bundled panel/status
  click smoke checks. Programmatic click smoke does not prove physical mouse timing.

### ARD-0050: Onboarding Preview Uses Fixture Data Sources

Decision:

General dashboard/panel onboarding and local token dashboard onboarding previews
use deterministic app-owned fixture data sources. They must not delete,
truncate, overwrite, or reinterpret the user's production stores.

Rationale:

The panel and dashboards are entry points. Testing onboarding by forcing a real
store into an empty state is fragile and can hide regressions in the actual
empty, loading, and content paths. A fixture data source lets the UI behave like
optional integrations are not installed while keeping local token, settings,
menu bar, and process state intact.

Rules:

- Preview mode is UI state owned by the relevant store or screen state owner.
- Fixture records are deterministic, local-only, and clearly synthetic.
- Production stores remain the source of truth when preview mode is off.
- Preview mode must not enqueue token events, run setup hooks, alter adapter
  diagnostics, reset importer cursors, or request permissions.
- Empty onboarding copy should be rendered from preview state, not by special
  casing a real database as empty.

### ARD-005A: Token Metering Lives Inside The AI Strip

Decision:

Token metering appears as a compact summary inside the existing AI strip of the
Spill Panel. The visible menu bar trigger continues to toggle the panel. A
separate native `Spill - AI Token Metering` dashboard may exist as a detail action from that
summary, Preferences, or menus, but it must not replace the panel as the primary
surface.

Rationale:

Token metering is AI usage state, so it belongs next to the existing local AI
tool status. Putting it behind Preferences, a web dashboard, or replacing the
panel makes the feature feel like setup work instead of a usable local meter.

Constraints:

- The status item remains a single small trigger.
- Left click continues to toggle the compact Spill Panel.
- The token summary must stay compact and must not turn the panel into a large
  dashboard.
- Secondary header lines in dashboard surfaces should not repeat counts already
  represented by metric cards, status pills, or rows.
- Detail actions must not start cloud sync, auth, network upload, or content
  collection.

### ARD-005A1: AI Process Visualization Is Derived Display State

Decision:

The AI area may show a compact process-state visualization derived from the
existing local AI status provider. It is display state, not a new data
collection channel. Tool status is based on process presence and aggregate
local resource metrics, not a threshold-based "active" classifier.

Rationale:

Users need a quick answer to "how many AI tools are active?" without opening the
token dashboard. The existing local process/configuration status already has
enough safe information to render a small chart or count summary.

Rules:

- The visualization reads only normalized AI status display models already
  produced by the local AI status provider.
- Status buckets may include running, configured/ready, unavailable, and
  warning/error when those states already exist. `Running` means one or more
  matching local processes exist. `Ready` means the tool appears installed but
  no matching local process is running.
- The UI must not present a separate `Active` count derived from process
  presence or arbitrary CPU thresholds. Current activity should be represented
  by numeric CPU percentage, memory usage, and process count.
- Process metrics are aggregated per AI tool across every matching process.
  Multiple processes are expected for terminal sessions, app helpers, language
  servers, local model servers, and Electron-based tools.
- The compact card should show aggregate process metrics when available. The
  detail popover should show aggregate CPU, memory, process count, and a short
  per-process list using safe executable names, pid, CPU, and memory.
- AI process metrics should use macOS public process APIs when available rather
  than parsing lifetime-average `ps` CPU output. Per-process CPU should be
  derived from the delta of `proc_pidinfo` cumulative user and system CPU time
  between samples, where 100% means one fully used CPU core. Memory should
  prefer `proc_pid_rusage` footprint values such as `ri_phys_footprint`, falling
  back to resident size when footprint is unavailable, so the UI better matches
  Activity Monitor's default Memory column. The provider should read a broad
  command list only for candidate discovery, then call expensive per-pid metric
  APIs only for known local AI tool candidate processes. It must cache only
  numeric pid, timestamp, and CPU-time sample state needed for delta
  calculation.
- The first sample for a new process may report zero or fallback CPU until a
  later sample exists. Dashboard and panel refresh loops should provide a
  moderate visible-surface refresh cadence instead of high-frequency polling.
- The separate token dashboard helper refreshes AI process status immediately
  when shown. While its window remains visible, one shared fallback task
  refreshes AI process status and requests token collection no more often than
  every 30 minutes. Closing the window cancels that task. SwiftUI user refresh
  actions remain immediate and do not wait for the fallback tick.
- Within each process, `AIStatusStore` coalesces in-flight refreshes and enforces
  a 15-second defensive minimum between background process scans. This is a
  coalescing floor, not a periodic timer; the visible dashboard's automatic
  fallback cadence is 30 minutes. The first request still runs immediately,
  and unchanged results do not publish new status state.
- The main status refresh loop keeps its 3-second cadence only while the Spill
  panel is visible. In the background it follows the user's refresh-interval
  preference, re-reading the delay on every tick so visibility and preference
  changes apply at the next sleep. Removed legacy scanner preferences do not
  gate this loop; old scanner values must not freeze live system chips.
- `SystemStatusRefreshCoordinator` owns that single loop. Manual and scheduled
  system reads share an in-flight refresh, including when settings or panel
  visibility replace the loop. A cancelled loop cannot schedule another tick,
  and a sleeping loop does not retain its owner. App termination stops the loop
  after hiding the panel, since hiding it can invoke the visibility callback.
  This cadence is independent of Sentry's 2-second App Hang detection threshold;
  the threshold is not a request timeout or a periodic logging interval.
- Additional Apple Silicon status fields remain in the existing CPU, memory,
  network, and GPU providers and the atomic `SystemStatusStore` snapshot. CPU
  load and uptime use system APIs; thermal state is qualitative. Memory pressure
  is mapped from the system pressure level, with unknown levels omitted. An
  event-driven network path observer supplies the preferred interface type
  without a second polling timer. GPU utilization and core count come through
  public IOKit registry APIs from optional driver properties, validated before
  display. These property names are best-effort data, not a promised cross-chip
  API; missing properties preserve the Metal device-information fallback.
  Sensor-key decoding, fan control, privileged helpers, and numeric temperature
  or RPM values are outside this slice.
- Settings impact map for the GPU panel module: `SpillSettings` owns
  `enabledStatusModules` in UserDefaults (the panel order is the fixed
  `SpillStatusModule.defaultOrder`; the never-written `statusModuleOrder` key was
  retired and any stored value is inert). A one-time
  migration enables GPU on existing installations; later Preferences opt-out
  persists. The main-process `PanelStore` reads these published settings to
  compose the compact panel, while `SystemStatusStore` reads the enabled set on
  its existing refresh. `@Published`/Combine propagates the change, panel-state
  change triggers a resize, and the next existing status tick supplies the
  value (within three seconds while visible). Preferences is the writer and
  the compact panel is the reader. Menu-bar CPU/memory/network glances, the
  separate AI token dashboard helper, web dashboard, private upload, sync
  payloads, and agent-facing usage summaries are unaffected because they do
  not read GPU module visibility or system sensor values. No cross-process
  notification or extra collector is introduced.
- First-class AI tool colors are a token metering dashboard presentation
  contract. Codex, Claude Code, and Antigravity/AGY must resolve through one
  shared color mapping used by sidebar tool cards, breakdown rows, and
  agent/process status cards. The shared mapping should use Codex teal, Claude
  orange/coral, and Antigravity/AGY blue as the product identity colors. Selected
  and unselected states may vary opacity but must not change the tool identity
  color.
- The visualization must not inspect prompts, transcripts, commands, file
  paths, repository names, shell history, logs, diffs, source content, process
  argument values beyond existing safe labels, or secret-bearing config values.
- It must not execute new network calls or paid model/API calls.
- It should degrade to the existing AI status pills when no chartable state is
  available.

### ARD-005A2: Official AI Service Status Uses One Local Network Owner

Decision:

The main Spill process is the only network owner for official AI service-status
requests. The separate token dashboard helper never constructs an independent
official-status fetch path. Both processes render one app-owned local JSON
snapshot and use content-free distributed notifications for refresh requests
and cache invalidation.

Data flow:

```text
Main panel click/refresh
  -> main CloudServiceStatusStore
  -> official provider status endpoints
  -> atomic local JSON cache write
  -> status-did-change notification

Token dashboard helper click/refresh
  -> refresh-request notification (force boolean only)
  -> main CloudServiceStatusStore
  -> official provider status endpoints when stale or forced
  -> atomic local JSON cache write
  -> status-did-change notification
  -> helper reloads only a newer cached snapshot
```

Rationale:

The official status is informational display state, not account data. A single
network owner avoids duplicate three-provider request batches and prevents the
main panel and helper from retaining unrelated in-memory snapshots. The local
cache already provides the persistence needed across process lifecycles, while
notifications provide immediate invalidation without polling or cloud state.

Rules:

- The existing healthy and incident cache TTLs remain the freshness policy.
- Opening a status popover may request a stale refresh; the explicit refresh
  button may force one. No launch-time, timer-based, or background polling path
  is added.
- The refresh-request notification contains only the force-refresh boolean.
  The change notification contains no payload. The official public snapshot is
  exchanged through the existing atomic local cache file.
- The helper reloads only a snapshot with a newer `fetchedAt` value so an older
  or duplicated notification cannot roll visible status backward.
- If the main process is not running, the helper activates it without bringing
  it to the foreground, then posts the refresh request. If no newer cache
  arrives within the bounded request window, the helper keeps the previous
  snapshot and returns to a retryable idle state.
- A successful main-process cache write posts one change notification. Cache
  write failure must not create another network side effect.
- Status guidance is a pure presentation mapping over loading state and the
  cached snapshot. Healthy official services direct users to local process and
  setup checks; incidents direct users to affected official services; unknown
  or incomplete status directs users to refresh or the official status page.
- The cache and notifications must not write token usage events, telemetry,
  account records, Private Usage Upload data, web dashboard data, settings sync,
  agent-facing summaries, prompts, commands, paths, logs, or source content.

Surface impact:

- Preferences: not applicable; no setting or control changes.
- Main-process compact Spill Panel/general dashboard: affected; it owns the
  official fetch and receives the shared guidance.
- Separate `Spill - AI Token Metering` helper: affected; it requests refreshes
  and reloads cache instead of fetching directly.
- Clock-adjacent AI glance: affected only through the existing main-process
  store; no new timer or request path is added.
- Web dashboard, Private Usage Upload, sync payloads, and agent-facing
  summaries: not applicable; official service status remains local-only and is
  excluded from those contracts.

### ARD-005C: Spill - AI Token Metering Uses A Separate Helper App

Decision:

The detailed `Spill - AI Token Metering` dashboard launches as a separate bundled helper app
from the main menu bar utility. The main Spill app remains an `LSUIElement`
accessory process with one status item. The dashboard helper uses regular app
activation so it can appear in Command-Tab/Alt-Tab style app switching and own
normal window commands such as Command-Q.

Rationale:

The compact tray and the detailed dashboard have different lifecycle and focus
expectations. Keeping the detailed dashboard in a separate process avoids
turning the menu bar app into a regular foreground app, prevents Command-Q in
the dashboard from terminating the tray, and lets users switch back to the
dashboard like a normal app window.

Rules:

- The helper app reuses the same executable code path but enters a
  dashboard-only delegate when launched from the helper bundle or explicit
  dashboard mode.
- The helper delegate owns only token metering dashboard state, local store
  reads, and dashboard refresh/collector requests. It must not create a status
  item, global hotkey, sleep guard, update UI, token bridge
  server, or compact panel.
- Main app entry points for the dashboard, including panel, status menu,
  Preferences, and main menu actions, route through one launcher command.
- The launcher should activate an existing helper instance when available and
  fall back to the old in-process dashboard only when the helper bundle is
  unavailable or launch fails.
- Closing or Command-Q from the dashboard helper terminates only the helper
  process. The main Spill menu bar process continues running.
- The local store remains app-owned and token-only. The helper must not add
  cloud sync, auth, prompt logging, transcript inspection, or broad filesystem
  access.
- The launcher passes the main bundle identifier into a helper it starts. That
  launch evidence means the main app is already running, so collection and
  status refreshes post distributed notifications without calling
  LaunchServices back into the main app. A directly started helper may use the
  asynchronous `NSWorkspace.openApplication` completion path once per helper
  process, but repeated refreshes must not emit reopen requests. The helper must
  not synchronously enumerate `runningApplications` or read each application's
  bundle identifier on the main actor.
- Token metering resource and language bundles are resolved once per helper
  process and reused across SwiftUI text lookups.
- One shared dashboard window-metrics owner defines the AppKit and SwiftUI
  minimum content size (`1060×640`). The AppKit window controller owns initial
  refresh, deferred collection, and visible-window refresh-loop lifetimes;
  SwiftUI appearance owns settings/observer synchronization only.
- Release verification must exercise the visible helper window rather than the
  existing no-window lifecycle smoke alone. The render smoke forces the first
  layout/display, validates the shared minimum content size, and enforces a
  local `1500 ms` regression budget before the Sentry `2000 ms` AppHang limit.

### ARD-005B: Local Token Metering Uses App-Owned Local Receivers

Decision:

The native app owns an app-local token usage store. The default receiver is a
local event queue directory that trusted hooks and adapters can write without
opening a network port. Writers create one unique `.tmp` file per event and
atomically rename it to `.json`; Spill imports complete `.json` files into the
same `TokenUsageStore`.

Rationale:

Project-specific setup would be easy to miss. A global local queue plus a
global agent setup prompt or runtime hook lets Spill work across projects while
keeping the safety boundary explicit. A queue directory is cheaper than a local
server, avoids a persistent port, and avoids shared-file append races between
concurrent agent hooks.

Rules:

- Local receivers store only numeric token counts, timestamps, model ids, and
  opaque ids plus safe enum labels such as `ai_tool`. Sync behavior is an
  app-owned policy applied after import, not a value selected by agent hooks.
- Local queue writers must never append to a shared events file. They must write
  a unique `.tmp` file, close it, then rename it to `.json` in the same
  directory so Spill never imports partial writes.
- Local receivers must reject or ignore prompt text, responses, commands, file
  paths, repo names, branch names, commit messages, terminal output, logs,
  diffs, source content, environment values, secrets, and arbitrary extra
  fields.
- Detailed task and token category breakdowns require exact runtime usage metadata supplied
  through the safe local event contract.
- `task_type` and `stage` are extensible safe workflow slugs, not closed enums.
  Spill publishes recommended labels, but AI runtimes, workflow hooks, and
  adapters may define custom reusable categories that match
  `^[a-z][a-z0-9_]{1,40}$`.
- First-class tool comparisons use raw exact token totals. Runtime adapters must
  normalize provider-specific cache fields into comparable raw input/output
  totals before storage. For Claude Code, raw `input_tokens` means
  `input_tokens + cache_creation_input_tokens + cache_read_input_tokens`.
  For Codex, `input_tokens` already includes cached input reads. Cost-weighted
  views may apply model-specific cache discounts later, but storage and
  default usage comparison must keep the raw exact counts.
- Dashboard presentation may aggregate local-only accounting buckets into
  display rows for fresh input, cache creation, cache read, and unsplit input.
  These rows are a display/analysis aid only. They must not alter
  `input_tokens`, `output_tokens`, `total_tokens`, event identity, workflow
  label grouping, or default tool comparisons.
- Pricing remains a presentation-layer estimate. The web repository owns the
  dated provider rate table and pins its review date in tests; the normative
  source pages are OpenAI's model catalog and GPT-5.6 announcement, Anthropic's
  standard API pricing, and Google's Gemini Developer API pricing as linked in
  the PRD. A rate refresh updates the source date, model table, estimator, and
  test fixtures together. Unknown pricing is represented as unavailable, and
  invoice-only adjustments are never inferred from token aggregates.
- `SpillSettings` persists the overview usage-input scope as a small string enum
  whose invalid or missing value falls back to `Include cache`. Snapshot
  aggregation keeps one complete raw accounting row set and separately records
  the exact uncached-input subtotal. The overview KPI projection uses raw input
  for `Include cache`, or exact uncached input for `Fresh only`, and keeps output
  unchanged. The menu bar store query applies the same projection to both daily
  and all-time AI values without changing stored totals. Unclassified input is
  never inferred as fresh. Raw accounting, stored events, and synced totals keep
  their cache-inclusive baseline regardless of this local preference. The local
  AI dashboard projects Work Type, Work Step, and Work Item aggregates from the
  selected scope without rewriting the stored event totals.
- Dashboard snapshot construction receives the selected input scope and uses a
  single exact token projection (`total_tokens` for Include cache, or
  `output_tokens + accounting_uncached_input_tokens` for Fresh only) for usage
  KPIs, period filters, tool filters and rows, model/project rows, trend buckets,
  comparisons, calendar totals, Work Type, Work Step, and Work Item totals and
  shares. Period and calendar store queries return both raw and exact-fresh
  totals in one SQL read so a scope change can rebuild from loaded events
  without reloading event history. Work Type, Work Step, and Work Item grouping
  must use that same event-level projection (`total_tokens` for Include cache,
  or `output_tokens + accounting_uncached_input_tokens` for Fresh only) instead
  of a separate raw `total_tokens` sum. Workflow coverage, source-detail, and
  raw input accounting projections continue to use raw totals.
- KPI comparison projects the current total from the applied snapshot's own
  input scope. Its previous-period comparison total is already projected by
  snapshot construction and must not be projected a second time. Pending
  setting changes do not change either side before the new snapshot is applied.
- The compact panel summary query returns both the complete raw total and the
  exact fresh total in the same store read. `TokenUsagePanelSummarySnapshot`
  projects only its headline total from `SpillSettings.tokenUsageInputScope`;
  tool, task, source, event-count, workflow, and detail rows continue to use the
  complete raw summary. Because the panel already observes `SpillSettings`, a
  scope change re-renders the headline without another store read or timer.
- SQL dashboard snapshot construction loads or reuses the all-period input-scope
  total map once per shared read transaction. The filtered and unfiltered
  snapshot passes and the surrounding period-filter result consume that same
  map instead of rescanning the complete event table for identical totals.
- The main process observes usage-input scope changes, forces a menu bar token
  refresh, and posts the existing distributed settings-change notification with
  a dedicated setting key. The running dashboard helper reloads that key from
  the shared defaults suite so its observed `SpillSettings` instance invalidates
  the overview KPI view immediately. This synchronization is notification-driven
  and must not add a polling timer, data upload, or dashboard process restart.
- A dashboard scope rebuild must not show scope-dependent KPIs, filter totals,
  model rows, trends, calendar values, Work Type, Work Step, or Work Item rows
  from different scope snapshots at the same time. Instead of redacting those
  surfaces during the rebuild, the view keeps rendering the previously applied
  snapshot's own scope (every scope-dependent value reads from that one
  snapshot, including the KPI headline) so nothing flashes a reload state; the
  view switches wholesale, in a single re-render, once the rebuilt snapshot for
  the newly selected scope lands. Workflow coverage, source-detail, and raw
  accounting rows remain cache-inclusive by design.
- A change of selection (tool, period, period offset, date, folder) is different
  from an input-scope rebuild: its title changes at once, so the applied
  snapshot records the selection it was built for and values of another
  selection are redacted. A bounded in-memory LRU of SQL-built snapshot pairs
  serves revisits; onboarding changes and deletions clear it. While a selection
  build is in flight, data-driven refreshes are deferred until it applies so
  continuous ingestion cannot starve it. No timer or polling is involved.
- `All` without period navigation is an unbounded date range on both the SQL and
  event-based paths. "Delete current scope" resolves a preview to an explicit
  span-id set using screen tool visibility, and deletes exactly those rows in one
  transaction; it does not rewrite the remaining history.
- Work Item rows of the SQL path are accumulated while source rows are read, so
  the intermediate source-row array is not held. The folder filter bar builds
  its buttons lazily: a long history holds thousands of folders.
- Folder and Work Item views are built from the same database aggregates; no
  selection outside the onboarding preview loads stored events to draw the
  screen. A folder narrows the aggregate, Work Item rows, tool totals and trend
  queries by `project_id`. A Work Item is one folder, Work Type, Work Step and
  local day: it narrows the already built view of its selection, reading only
  that folder's rows and that day's range, so selecting or clearing it does not
  aggregate the whole range again. The view without the focus is kept for the
  current data revision and shares its Work Item rows with the screen.
- The unfiltered half of a folder view carries no Work Item rows. Folder views
  join the bounded snapshot cache; Work Item views do not. A folder view has no
  previous-period comparison, as its events load never covered that window.
- The events path remains for the onboarding preview, synchronous rebuilds and
  the delete preview. Database-built views publish no event-derived live-update
  ids; changed rows are highlighted from snapshot differences.
- Runtime importers preserve pricing-relevant token accounting separately from
  the strict usage event JSON. The strict event schema remains limited to raw
  `input_tokens`, `output_tokens`, `total_tokens`, and `token_breakdown`.
  App-owned storage may attach local-only accounting fields for uncached input,
  cache-creation input, cache-read input, unclassified input fallback, and
  reasoning output. External file adapters that cannot write SQLite directly
  may write a same-basename `.accounting` sidecar beside the `.json`/`.jsonl`
  inbox event file; the sidecar may contain only span id, safe tool label, and
  numeric accounting buckets.
- The SQLite span primary key is the persisted event identity. Schema upgrades
  advance legacy versions without deleting rows based on matching usage,
  timestamps, or time windows. Aggregate upload likewise preserves distinct
  spans; safe numeric fields are not an alternative identity.
- Same-span raw-total repair replaces complete incoming accounting as one unit.
  Missing incoming accounting retains prior detail only when both raw input and
  output are unchanged; changed totals clear all four accounting columns in the
  same UPSERT. This preserves raw usage without presenting stale attribution or
  producing rows that event decoding rejects.
- Event identity is separate from display totals. When changing a runtime
  measurement baseline, importers should preserve stable event identity where
  possible and repair numeric totals in place instead of duplicating historical
  rows. Claude Code uses `input_tokens + cache_creation_input_tokens` as its
  `span_id` input component while storing cache-read-inclusive raw
  `input_tokens`.

The [October 2026 architecture review](../design/architecture-review-2026-10.md)
records the bounded integrity corrections and remaining runtime-identity,
connection-generation, and importer privacy design work. Deferred proposals are
not implemented architecture decisions.

### ARD-005B2: Token Usage Separates Runtime Diagnostics and User Visibility

The AI tool visibility setting now also governs Spill-owned work for that
tool. The persistence owner remains `SpillSettings` and its existing hidden-tool
sets; absent keys still mean all supported tools enabled, so no migration is
needed. Preferences writes the setting and posts the existing distributed
visibility notification. The main app applies its local setting to the
collector and status provider immediately; the dashboard helper reloads shared
defaults on the distributed notification. The collector checks the set before
each active importer and limit capture, and cancellation checks stop an importer
already in progress after a tool is disabled. The status provider filters
installation, version, process, and metrics work by enabled tool. An empty
enabled set skips the `ps` subprocess. Runtime adapters consult an atomic,
app-owned enabled-tool snapshot before parsing usage; installed hook entries
remain in place for reversible re-enablement and user-owned hook chains.
Smoke startup leaves the installed enabled-tool snapshot unchanged. Retiring
a tool removes live discovery and controls, while historical token-only rows
and rollups remain stored; legacy Ollama payloads decode as unknown.

Settings impact: Preferences, compact Spill Panel, separate AI dashboard, and
menu-bar AI glance are affected. The local token store retains prior events and
cursors. Private Usage Upload and agent-facing summaries read the retained
store and are not rewritten by this setting; newly disabled tools add no new
events. The web dashboard receives no new events from disabled tools after
the setting takes effect. No additional timer, collector, network request, or
sync path is created. Main-process setting application and the distributed
reload should be visible on the next UI update, without restart or polling.

Decision:

Dashboard, panel, Preferences, and menu-bar token content use the supported
agent set (Codex, Claude Code, and Antigravity/AGY) minus the user's hidden
tools. Runtime installation is not a display gate. Current process presence is
not a display gate. Eligible usage totals still come from the app-owned
`TokenUsageStore`.

Agent-status presentation uses the canonical ordered projection Codex, Claude
Code, then Antigravity/AGY. `AIStatusStore` keeps the raw provider result
separately from the presentation list. Each refresh merges a detected status
into the matching canonical card by `LocalAIToolKind`; missing supported tools
receive a neutral presentation state without changing the order. Additional
non-dashboard statuses may follow the three canonical agent cards.

Setup, adapter diagnostics, and history-import availability consume the raw
detected-status list. They must never infer installation from the presentation
list or its neutral cards.

The Preferences AI Visible toggle list always shows the three supported agent
tools. Spill setup files, adapter hooks, importers, prior Spill installation,
and runtime discovery do not change whether a row appears. The user's show/hide
preference (`hiddenTools`) is the only normal display filter across the AI
dashboard and compact-panel AI surfaces. Runtime and adapter connection state
remain available through separate Setup and history-import UI.

Rationale:

Process presence answers "is this tool running now?" Installation answers
"can setup or history import target this runtime?" Adapter connection answers
"is Spill actually collecting for this tool?" Token usage answers "what exact
usage has been recorded?" These signals have different lifecycles. A valid
stored Codex row must remain visible even when runtime discovery misses a
user-managed installation path. The AI Visible toggle controls token display;
setup and connection state remain separately inspectable and repairable.

Rules:

- `TokenMeteringToolAvailability` owns the supported token-agent set and the
  separate installed-runtime mapping used by Setup and history import.
- Dashboard, panel, and menu-bar token content includes only
  `supportedTools - hiddenTools` in normal mode.
- The Preferences AI Visible toggle list uses `supportedLocalToolKinds`. It
  must not read or depend on runtime discovery, adapter connection diagnostics,
  shared setup-script roots, hook files, importer state, or
  `TokenMeteringSetupActionStore`.
- Dashboard agent-status cards and compact-panel token summaries use the
  supported tools minus `hiddenTools`. Menu-bar server health and history-import targets
  continue to use `installedTools` alone, so only real local runtime targets
  are inspected, reported, or repaired from those surfaces.
- Advanced dashboard mode may add stored OpenAI SDK and `unknown` history to
  the current token-display set, but it must retain `hiddenTools` for supported
  agents and must not delete any rows.
- AI process status panels may read running state from `AIStatusStore`, but
  token totals, sidebar tools, panel summaries, Work Items, dashboard filters,
  history-import rows, and AI-visible toggles must never use running process
  state as eligibility.
- Store queries must use the eligible tool set. Uninstalling a runtime does not
  delete or rewrite its stored usage, labels, aliases, or cursor state.
- Manual Private Usage Upload Sync Now is an upload and freshness action for
  encrypted web backup. It must not be required for local token usage to appear
  in the native panel, menu bar, or local dashboard.
- Dashboard, panel, and menu bar refresh actions may request lightweight local
  collection or event inbox drains, but visible usage must refresh from the
  app-owned store through direct reads or store-change notifications.
- A collection-completion notification without a store change must not rebuild
  the full dashboard snapshot. Local and distributed store-change notifications
  are the invalidation authority for newly imported usage.
- The visible dashboard helper's periodic loop requests collection but does not
  race that asynchronous request with an immediate pre-collection snapshot.
  Initial display and explicit manual refresh may still read the store directly.
- Dashboard and menu-bar automatic collection requests use one shared
  30-minute recovery cadence. Atomic inbox events and store-change
  notifications remain the immediate freshness path, so the longer fallback
  does not delay newly delivered token events.
- Timer-driven collection requests (`dashboard_refresh`, `menu_bar_status`) are
  paced: each active importer and passive limit capture runs at most once every
  20 minutes for non-user requests, and requests arriving mid-collection merge
  into one follow-up pass instead of queueing one full re-run each. The inbox
  drain stays unthrottled so hook-written events import immediately. Explicit
  user actions (`app_launch`, `panel_open`, `manual_refresh`,
  `private_usage_upload`) always run every importer. The dashboard helper
  distinguishes the two flows: its periodic loop requests `dashboard_refresh`,
  while the user's refresh button and the deferred open-time refresh request
  `manual_refresh` so a tap or a fresh open never waits out the pacing floor.
- Until a dashboard surface requests its first full snapshot load, store-change
  notifications refresh only visible summaries. The main process defers panel
  SQL while closed and requests the latest summary as opening begins. Repeated
  requests reuse the same day bounds, data revision and visible tools when
  the Glance input scope or panel language and advanced mode also match.
  Both input scopes are in the panel summary. A failed read leaves the last
  display intact and allows a retry on the next request. The main process
  holds a dashboard store solely for those summaries, so it must not pay for
  full snapshot SQL builds nobody reads; the dashboard helper (or the in-app
  fallback window) establishes the full-refresh contract with its first load
  request. That request latches: a transient first-load SQL failure restores
  `loadState` to `.idle` for retry, but change notifications keep retrying the
  full snapshot for the surface that asked instead of downgrading to
  panel-summary-only.
- `allPeriodInputScopeTotals` reads a per-tool, per-UTC-day SQLite rollup kept in
  the same write transaction as `token_usage_events`. The all-time value and
  complete UTC days come from the compact rollup; only partial UTC days at a
  local-calendar period boundary read raw indexed events. Insert, update, and
  delete triggers keep raw and exact-fresh totals consistent, and schema version
  12 seeds the rollup from existing history. The result remains cached against
  the store's data revision plus the local day and filter set. Reads on a
  caller-provided database transaction bypass that in-memory cache in both
  directions, while the transactional rollup itself remains safe because it is
  committed atomically with the source event mutation.
- The distributed store-change notification carries the posting process id, and
  the posting process ignores its own echo: the in-process notification already
  handled that change, so reacting to the echo would run the same reads twice.

Dashboard calendar interaction:

- `TokenUsageDashboardSnapshot+CalendarProjection` replaces only calendar fields
  on the existing immutable snapshots. Month movement reads one shared heatmap
  aggregate for the filtered and unfiltered halves; it does not rebuild analytics
  or hydrate events. The store reuses this projection only after a completed
  snapshot, with no pending data/scope refresh and the same store data revision.
  It checks generation before SQL and publication, checks revision again before
  publication, and falls back to the current full request when reuse is unsafe.
- `loadDashboardDayTokenTotals` reads complete UTC days from the existing
  per-tool rollup. When a local midnight divides a UTC day, one indexed range
  query sums the shorter interval. Subtracting its count and both totals from
  that day's rollup yields the other interval in the same read transaction.
  Clipped UTC days and days with multiple local boundaries use exact half-open
  ranges. Calendar boundaries preserve DST and fractional offsets. Event counts
  retain populated days with zero fresh tokens. Failed reads discard all results.
- SQL snapshots cover every selection, including calendar days with folder or
  Work Item selections. Every focused aggregate uses the selected
  local day range; the period chips and heatmap keep their broader eligible-tool
  scope. Day selection disables period navigation/comparison, preserves its
  localized title/selection, and scopes freshness timestamps to the day.
- Session and trend source queries omit UTC quarter-hour slicing only when their
  exact query range is contained within one local calendar day. Wider ranges
  retain the existing slice grouping. This removes redundant string bucketing
  without merging events across local days.
- The synthetic 100K fixture and benchmark live in
  `TokenUsageDashboardLargeFixture` and
  `TokenUsageDashboardCalendarPerformanceTests`; boundary/filter parity is checked
  by `TokenUsageCalendarDayAggregationTests` and `TokenUsageDashboardDaySQLTests`.
  See `.agents/design/architecture-review-2026-10.md` for observed before/after
  timings and their measurement limits. No schema, polling, or sync path changes.

Store open cost:

- Opening the events database must not scale with history. Whole-history
  maintenance passes (`backfillDashboardColumns`,
  `normalizeStoredCreatedAtValues`) run once per store behind the
  `historyMaintenanceUserVersion` stamp, which is written only after the rest
  of the schema chain completes. They previously ran on every open and read
  the entire event table to find zero rows (about 1.2 s at ~330k events on a
  warm cache), which surfaced as multi-second main-thread App Hang reports.
  Any new maintenance pass that scans history must be version-gated the same
  way, never run unconditionally at open.

Usage limit snapshots:

- `TokenUsageDashboardLimitStore` reads limit JSON on a serial utility queue,
  retaining at most one follow-up for a notification burst and publishing only
  changed values. SwiftUI callbacks never read the file synchronously.
  Panel-summary-only refreshes suppress unchanged summary and error publications,
  matching full dashboard refresh behavior.

- `TokenUsageLimitSnapshotStore` persists the latest limit reading per
  `(ai_tool, limit_key)` in one local JSON file beside the token-metering
  store, separate from the strict usage-event schema. Partial writers merge
  one limit at a time by `limit_key`. A writer with an explicitly complete
  group may reconcile only that bounded key prefix: Codex replaces one
  `limit_id:` group, so `secondary: null` removes that sibling but cannot erase
  another named pool. The reconciliation loads and saves the existing array
  once under the store lock and retains no new cache, timer, watcher, or
  persisted scope field. Age-out runs on each limit's own clock — two windows,
  floored at seven days — and reads resolve closed windows to their post-reset
  value. An exact reading outranks an estimate, and a still-fresh exact reading
  is not downgraded when a cache goes missing for one pass. Corrupt or missing
  files render no gauges and never affect metering.
- The same capture pass writes a separate local daily limit-usage file keyed
  by Gregorian local day, tool, and limit key. Each newer exact percentage
  reading advances the day's end and peak and adds the observed positive
  difference. A known or observed window reset adds the new window's used
  percentage instead of discarding prior accumulation. The first reading is a
  baseline, not an invented zero. This history stays separate from the strict
  token-usage event schema and latest-snapshot display file.
- `TokenUsageCodexLimitCapture` tail-reads only the newest few Codex session
  files during the collector's paced pass (same pacing state as the active
  importers), selects the newest complete payload independently per `limit_id`,
  and stores one server-exact snapshot per present window plus credits when a
  balance exists. It reads only numeric limit fields, safe identifiers, and
  timestamps. Each snapshot's `capturedAt` is the session line's own timestamp
  — the moment the reading was true — not the scan time, so a Codex gauge ages
  honestly once Codex stops running. Claude does the same with the cache's
  `fetchedAtMs`; only estimates are stamped now, because an estimate is
  computed now.
- `TokenUsageClaudeLimitCapture` reads the cached utilization limits from
  Claude Code's state file — numeric percents, reset times, window kinds, safe
  scoped model display names — into `client_cache` snapshots stamped with the
  cache's own fetch time. The client has already renamed that state once,
  silently demoting every Claude gauge to an estimate, so the payload is
  located by shape: `cachedUsageUtilization` first, then a deterministic
  sorted-key scan of top-level values for an object holding limit entries. An
  entry qualifies as a window gauge when it carries a percentage *and* a reset
  moment, which admits a renamed window while excluding spend and credit rows;
  an unrecognised `kind` becomes a gauge with no window length, so it lists in
  the popover rather than claiming a slot. Expired entries are kept, because
  the store resolves a closed window to its post-reset value. When at least one
  snapshot is stored the estimated Claude gauges are skipped for that pass.
- `TokenUsageClaudeStatuslineCapture` reads the file written by the installed
  status line adapter (`adapters/claude-code/spill-claude-statusline.mjs`).
  Claude Code hands a status line script `rate_limits` on every render, which
  is Claude's only source that refreshes while the tool runs; the adapter
  extracts numeric limit fields, window identifiers and reset timestamps only,
  and chains the previously configured status line so wrapping it changes what
  Spill knows and nothing about what the user sees. The capture merges only
  when its reading is newer than the stored one, and mints the same limit keys
  as the cached-utilization capture so the two update one limit. Readings are
  tagged `server_exact` because that tag records whether the source keeps
  writing, which is the property the post-reset derivation depends on.
- `TokenUsageLimitCaptureDiagnostics` writes one content-free record per Claude
  capture pass to `token-metering/diagnostics/claude-limit-capture-last.json`:
  fixed booleans and counts only (state file found/parsed, utilization found,
  found by structural scan, limit entry count, windowed limit count) plus a
  timestamp. It stores no paths, keys, or inspected values. Without it, an
  exact source that moves is indistinguishable from one that never existed.
- No Antigravity credits gauge exists: the `modelCredits` state value is an
  internal sentinel (`availableCreditsSentinelKey`), not a user-facing
  balance.
- `TokenUsageAntigravityLimitCapture` runs the installed native CLI's
  `-p /usage --output-format json` status command (requires version >=1.1.11).
  It validates `SUCCESS`, command `usage`, zero turns, and finite fractions in
  0...1. A dedicated parser accepts only Gemini/Claude-GPT five-hour/weekly
  quota fields and mints fixed `agy_quota:<pool>:<window>` keys and labels.
  Each valid complete pool replaces only its own prefix in the existing
  snapshot store; failed or malformed pools preserve their previous readings.
  Readings use successful completion time and `client_cache`, withdrawing an
  expired percentage until re-read instead of deriving full allowance.
- The AGY command runner uses an empty private temporary working directory,
  a 90-second deadline, a 1 MiB output bound, discarded stderr, and an owned
  process group that is terminated on completion, timeout, or cancellation.
  An inherited private ownership marker identifies new same-user helper
  processes that detach from that group; cleanup compares only that exact
  marker, skipping argument bytes and never decoding or logging other process
  environment fields. Existing processes are excluded from ownership discovery.
  It never reads credentials or calls a vendor endpoint directly. The CLI owns
  status authentication/networking; no model turn or usage event is generated.
  A nonblocking local capture lock and 15-second snapshot reuse prevent
  simultaneous main processes from duplicating a status fetch. It reuses the
  collector's enabled-tool filter, 20-minute pacing floor, and forced refresh
  reasons. No new polling, watcher, setting, upload, or token schema is added.
- Surface impact: Preferences retains the existing AGY visibility control;
  the helper dashboard receives AGY limits through the existing collection
  completion notification and shared snapshot file. The compact panel and
  clock-adjacent AI glance currently do not consume limit snapshots, so their
  token summaries stay unaffected. Latest snapshots and agent-facing token
  summaries stay local. A separate observed daily percentage summary can flow
  through opt-in Private Usage Upload to the web dashboard. Hiding AGY
  propagates through the existing shared-defaults/distributed-notification
  bridge and cancels pending capture.
- No estimated gauge exists. `TokenUsageEstimatedLimitCapture` derived a
  percentage from the tool's own observed high-water burn, which is a different
  quantity from the vendor limit percentage the chip appears to report; beside a
  real server number in identical units it read as fact. It was removed, and the
  snapshot store filters any `estimated` row still on disk out of every read so
  retired values cannot resurface. The `estimated` source case survives only so
  older snapshot files keep decoding.
- The dashboard tool-tab limit line derives its chip slots from the windows present
  in the data — shortest `window_minutes` first, at most two, labels derived
  from the number (`300` → `5h`, `10080` → `Wk`) — instead of a per-tool "most
  constrained" headline. Ordering by window length keeps every tool on the same
  basis; deriving the pair rather than hardcoding `5h`/`Wk` keeps the strip
  honest about accounts that have no five-hour window at all (Codex sends
  `secondary: null` on those plans) and lets a new window render without a
  release. When several limits share a window the unscoped one represents the
  slot, then the tightest. Codex derives that scope from its existing key: the
  default `codex:` group is account-wide and other `limit_id:` groups are
  named/model-specific, with no schema field added. A named-only slot includes
  both pool identity and the compact window label instead of displaying an
  ambiguous bare `Wk` or `5h`. Extras, unwindowed limits, and credits sit behind
  `+n` in the popover. File sources are passive; AGY uses its bounded native
  status command. Each visible gauge states its own age past
  30 minutes and dims once it outlives its window. An older model pool cannot
  age or dim a fresh account-wide gauge or the whole chip. A chip is drawn for
  every unhidden tool that can report a limit, whether or not a reading exists
  yet, because a chip that comes and goes is harder to read than one that is
  blank until its tool reports. Antigravity is excluded from that placeholder
  set so an unavailable or unsigned-in CLI does not render an empty chip;
  the exclusion is display-only, and any tool with an
  actual reading renders regardless of the placeholder set. The strip consumes
  snapshots pre-filtered through the same
  `TokenUsageDashboardToolVisibility.visibleTools` rule as every other
  dashboard surface, so user-hidden tools render no limit chips.
- The dashboard renders limits inside each sidebar AI tool card from the snapshot file
  and refreshes on the existing panel-summary publisher — no dedicated timer.
  `TokenMeteringDashboardLimitsPresentation` owns grouping, slot selection and
  formatting as a plain value; `TokenMeteringDashboardSidebarLimits` draws one
  tool's readings (window label, remaining value, bar, reset time, a clock mark
  past the stale threshold) as a button sibling to the card's select button,
  never nested in
  it. A limit's name is its window ("Weekly"); when another limit of the same
  tool would read the same, the name already in its label is added, and nothing
  is invented when the label only names the window. The card, its accessibility
  text and the popover use that name (the popover keeps Antigravity's pool
  label). A name too long for one line wraps. Reset times, capture age and source live in the tooltip and popover. The AGY display
  filters snapshots to `agy_quota:gemini:` before grouping, so only its five-hour
  and weekly windows appear, without a Claude/GPT popover or extra count.
  Capture/storage still validates both pools independently. Cards receive
  caller-formatted strings and preserve native button focus and popovers.
  Ring thresholds are shared surface-wide: warning at 20% remaining, critical
  at 5%; estimated readings always carry a `~` prefix.
- If the read-only stats helper shows usage records while native UI is empty or
  stale, investigate store drain, notification propagation, dashboard filter
  state, and user-hidden tool settings before changing importers, upload sync,
  or token schemas.
- Display mismatch diagnosis must preserve the token metering privacy boundary:
  do not inspect prompts, responses, commands, file paths, logs, transcripts,
  source content, shell history, environment values, or secrets.

### ARD-005B1: Explicit Local History Import Reconciles Known Runtime Stores

Decision:

Token metering settings must expose an explicit "Import Local History" action.
Each run attempts the selected installed first-class local runtime importers.
The normal All action resolves the current installed tool set first and does
not start importers for absent runtimes. It imports exact historical usage only
from known local runtime stores. This is a user-initiated local backfill and
reconciliation job, not automatic install behavior and not cloud sync.

Rationale:

Long-time users can have useful exact token usage records before installing
Spill metering. A one-time backfill closes that gap, while repeated explicit
imports should also recover late same-day records such as Claude Code subagent
transcripts. The job must be idempotent because users can close Preferences,
reopen settings, retry after interruption, or run the import multiple times.

Rules:

- The import job is owned by an app-wide coordinator, not by the Preferences
  view lifecycle.
- One explicit All run must attempt each currently installed supported runtime
  and report per-tool results. Per-tool rows and actions are shown only for
  installed supported runtimes. The selected scope is not limited to whichever
  runtime process is currently running.
- Importers may parse only exact numeric usage records and safe opaque metadata
  from known runtime stores.
- Repeated imports for Codex, Claude Code, and Antigravity/AGY may repair raw
  numeric totals and local-only accounting buckets for an existing stable
  `span_id`; they must preserve existing workflow labels, local grouping
  metadata, and display aliases instead of creating duplicate historical rows.
- Event identity, cursors, same-day reconciliation, checkpointing, and
  duplicate handling are specified in `specs/token-history-import.md`.
- Local history import only writes the app-owned local usage store and local
  cursor/diagnostic state. Future cloud usage sync is a separate opt-in app
  policy.

### ARD-005E: Private Usage Upload Uses Optional Runtime Configuration

Decision:

Expose the Private Usage Upload preferences surface as an optional token
monitoring action in app builds, while keeping web and relay endpoints supplied
through the existing environment and `Info.plist` configuration path.

Rules:

- Local token metering remains active without login, web connection, cloud
  upload, telemetry, or a running web app.
- The Sign In and Connect button opens only a configured safe web URL. If the
  web URL is absent or invalid, the button is disabled instead of falling back
  to a hardcoded production URL.
- `moru-web` owns `/connect-device`, `/spill/dashboard`, and the same-origin
  `/api/private-usage-relay` native API. Configured legacy hash routes normalize
  to these path routes. The former `https://spill.thdev.app` production origin
  on its standard HTTPS port migrates to `https://getmoru.com`; explicit custom
  origins and runtime-over-bundle precedence remain intact. HTTP is permitted
  only for `localhost` and `127.0.0.1` development origins. HTTP `localhost`
  normalizes to `127.0.0.1` with its port preserved, matching the Moru local
  OAuth callback origin and keeping connection, dashboard, and relay traffic
  on one browser origin. HTTPS hostnames are not rewritten by this local rule.
- Configuration impact: existing build variables and bundle `Info.plist` keys
  remain the persistence owner, with runtime environment overrides for debugging.
  Missing configuration stays disabled; no Preferences, credential, encryption
  key, or upload acknowledgement state is migrated. Preferences connection and
  dashboard links, the dashboard helper's web link, and the main-process upload
  coordinator use the shared URL resolver. The compact panel and clock-adjacent
  AI glance do not read these URLs and remain unaffected. Configuration becomes
  effective at process launch; links resolve it when activated. No new settings
  transport, notification, polling, collector, or network path is introduced.
- Deep-link connection handling may be registered in app builds, but it stores
  only the write-only device credential returned by the configured relay.
- Private Usage Upload secrets use one Keychain generic-password item per
  environment. That item contains the device upload credential, browser
  key-wrapping secret, and local bucket sealing-key ring as a JSON bundle. The
  app may migrate older per-secret Keychain items into that bundle, then delete
  the legacy items best-effort. This keeps macOS authorization prompts to one
  connection item instead of one prompt per secret.
- Preferences, panel, and dashboard entry paths must not synchronously read that
  Keychain bundle or compute dirty upload buckets on the main actor. Connection
  state, queued-bucket counts, and migration checks must refresh through
  background tasks so opening Token Metering settings stays responsive.
- Automatic and manual uploads still require a saved connection and explicit
  `privateUsageUploadEnabled` setting.
- SQLite maintains a private-usage event-change journal through insert, effective
  update, and delete triggers. Upload state persists the last processed change
  id and pending local day ids. A schema upgrade seeds the journal once from
  existing rows so established installations can backfill without returning to
  full-history scans on later runs.
- Upload planning merges journal entries newer than the persisted cursor with
  pending day ids, selects at most one bounded batch, and loads events only for
  those local-day intervals. Ineligible current-day or pre-connection automatic
  work remains pending instead of being lost when the journal cursor advances.
- The planner applies a seven-local-calendar-day upload window before hashing
  quota history or loading event intervals: today and the preceding six days,
  using the bucket builder's calendar and timezone, never a fixed seconds offset.
  It drops expired pending/journal days from the plan and advances the existing
  cursor only after full relay acknowledgement or a verified no-op. A caller's
  later earliest-bucket bound remains effective but cannot widen this window.
  Reconnect/history backfill passes through the same planner. Local event rows,
  accounting, dashboard history, and quota history are never deleted by this rule.
  This changes no setting, IPC, timer, collector, auth, payload schema, or upload
  cadence. Preferences controls, compact panel, helper dashboard, menu-bar AI
  glance, and agent summaries continue reading complete local data; the existing
  main-process uploader limits the next cloud sync. Server expiration and web
  availability labeling follow in the hosted repository after the app release.
- Persisted local-day ids are Gregorian `yyyy-MM-dd` values. Both formatting
  and interval parsing use a Gregorian calendar with the bucket timezone;
  `Calendar.autoupdatingCurrent` may still define local midnight boundaries but
  must not reinterpret the persisted year under a non-Gregorian user calendar.
- Daily aggregate `generated_at` is derived from the latest included event
  timestamp, not wall-clock sync time. Identical daily content therefore keeps
  stable encrypted and shared-summary hashes across retries and later runs.
- Dirty day ids are also passed to aggregate construction. When a selected day
  has no remaining events after a delete or reconciliation, the builder emits a
  deterministic zero aggregate whose `generated_at` is local day start. The
  existing bucket key is therefore replaced through the normal compatible
  upload contract instead of remaining stale remotely.
- Environment-scoped upload state stores a SHA-256 sync-target fingerprint over
  the relay device id and wrapping-key id. A first connection, changed target,
  or reconnect after disconnect clears acknowledgements and seeds pending day
  ids from all current local event dates while advancing the journal cursor to
  the checkpoint captured with that seed.
- The journal cursor and processed pending days are committed only after the
  relay acknowledges every requested bucket/summary, or when rebuilding the
  selected days proves there is no uploadable content change. Transport and
  partial-acceptance failures preserve the previous state for retry.
- Once that state save completes, the store prunes journal rows through the
  minimum committed cursor for every environment with a saved connection. The
  state save happens first so pending unprocessed days remain recoverable,
  pruning failure is harmless growth, and rows newer than the slowest connected
  environment cursor remain available for the next plan. Explicitly disconnected
  environments are excluded because their next connection forces a full resync.
- Upload status derives encrypted-bucket and shared-summary queue counts from
  one upload plan. Status refresh must not repeat the same SQLite range reads,
  aggregation, and sealing work independently for each count.
- Automatic upload and Manual Sync Now must request the local token collection
  and inbox drain path before building encrypted daily buckets. This freshness
  pass must remain local-only, use existing exact-usage importers/queue drains,
  and must not inspect prompts, transcripts, source files, shell history, or
  arbitrary logs to infer usage.
- Dirty daily buckets must aggregate the same local-only accounting buckets
  used by local cost views. The encrypted plaintext includes accounting totals
  inside each aggregate token-total object, including top-level totals and
  grouped tool, model, task, stage, workflow, and Work Item totals. Unknown or
  legacy rows without accounting are counted as unclassified input so model
  pricing can remain honest without pretending cache splits were known.
- Daily bucket building also reads the optional local daily limit history.
  It places a safe numeric limit summary in both the encrypted aggregate and
  plaintext shared summary. The upload planner compares per-day history hashes
  with acknowledged hashes, so a limit-only day or a later limit reading
  triggers the existing bounded upload path without a token event or new timer.
  Acknowledged hashes advance only after relay acceptance or a verified no-op;
  reconnecting to a new target clears them for resync.
- Dirty shared summaries are a plaintext aggregate mirror for member-readable
  dashboards and fallback views. They must include the same safe Work Item
  aggregate list as the encrypted daily aggregate so dashboards do not lose
  Work Item rows when they render shared summaries instead of decrypted buckets.
  Allowed Work Item fields are limited to id, AI tool, task type, stage, model,
  token totals, first event timestamp, and last event timestamp. Shared
  summaries must reject or omit prompt text, responses, commands, file paths,
  repo names, branch names, terminal output, logs, diffs, source content,
  environment values, secrets, raw event ids, `run_id`, and `span_id`.
- Every token-total object in encrypted aggregates and shared summaries carries
  the numeric accounting totals needed for cache-aware pricing. When an
  accounted event reports fewer measured input tokens than its raw input total,
  aggregation adds the remainder to unclassified input. Relay validation may
  normalize a missing safe remainder but must never strip valid accounting
  metadata or infer a cache split.
- Automatic upload keeps the daily completed-bucket cadence. Manual Sync Now may
  include the current local day's partial aggregate so explicit user sync can
  update the web dashboard's work-item list without waiting for the next day.
  Current-day partial uploads must use the same daily bucket identity and be
  replaceable through the existing encrypted bucket upsert path.
- Missing relay configuration fails closed through the unavailable relay client.
  It must not trigger local data loss, prompt inspection, or raw event upload.

### ARD-005D: Agent-Facing Status Uses A Read-Only Local Stats Helper

Decision:

Install a small read-only stats helper beside the setup helper so agents can
answer explicit user requests such as "spill" or "Spill status" from the
app-owned local usage store.

Rationale:

The local dashboard remains the rich UI surface, but users may ask the active
agent for a quick status report while staying in the agent conversation. The
helper keeps that path deterministic and privacy-scoped without asking agents to
hand-write SQLite queries or inspect runtime logs.

Rules:

- The helper reads only the app-owned `token_usage_events` store and sanitized
  usage JSON fields needed for numeric input/output aggregates.
- The default query is self-scoped to the current runtime tool using
  `SPILL_TOKEN_USAGE_AI_TOOL`, `SPILL_AI_TOOL`, or the Codex default when no
  runtime env label is installed.
- Agent-facing instructions must include explicit commands for all first-class
  runtime labels: `--tool codex`, `--tool claude`, and `--tool antigravity`.
- The helper may output aggregate totals, event counts, model/task/stage
  breakdowns, token detail categories, and recent activity.
- The helper must not write usage events, labels, diagnostics, hooks, importer
  cursors, or setup files.
- The helper must not inspect prompts, responses, commands, file paths, repo
  names, branches, terminal output, logs, diffs, source content, environment
  values, transcripts, shell history, or secrets.
- A stats helper run is not evidence that the current turn was recorded. It is
  only a read-only report over events that already exist in the local store.
- The helper's sibling accounting module queries existing local accounting
  columns only when the schema supports them. Null, invalid, or missing fields
  leave input unclassified; any unaccounted remainder also stays unclassified.
  Old stores do not require migration.
  Raw totals remain unchanged. Fresh plus output and the reference-weighted
  index are separate subtotals, with input coverage and excluded input shown.
  Weights are fresh 1, cache creation 1.25, cache read 0.1, output 1; they are
  a declared comparison convention, not provider rates or invoice estimates.
- Context-size statistics use average/maximum raw input per stored event.
  Session ranking groups by `(ai_tool, run_id)`, filters invalid opaque ids,
  and returns the top N per tool with raw token share. Work Item grouping and
  local aliases are not used for this runtime-session view. The helper and its
  accounting and presentation modules install together; no settings, timers,
  collectors, sync payloads,
  event-schema keys, or stored usage rows change.
- Custom workflow labels must not encode task text, feature names, project
  names, file names, branch names, ticket ids, user names, or private content.
- The `ai_tool` label is additive and content-free. Missing labels from older
  local events decode as `unknown`; new hook-submitted events should include one
  of `codex`, `claude`, `antigravity`, `grok`, `openai`, or `unknown`.
- `run_id` is an opaque grouping key only. Dashboard copy must not imply that it
  is a chat title, project name, or human-readable session name.
- Human-readable session display names require a separate local alias or
  configured safe label source. The alias must be local-only, user-controlled or
  supplied as a reusable safe slug by a trusted hook, and must never be inferred
  from prompts, commands, file paths, repo names, branch names, ticket ids,
  transcript text, logs, source content, user names, or other private content.
- Cloud sync must not be triggered by local events.
- Future account sync must keep token usage data sync and settings sync as
  separate opt-in scopes. Usage data sync may never imply syncing local aliases,
  adapter setup preferences, or dashboard display preferences.
- Settings sync must support selected-setting sync in addition to all-settings
  sync so sensitive or workflow-specific local preferences can stay local while
  usage aggregates sync.
- Global agent setup instructions must be silent and must not add metering
  status lines to normal assistant replies.
- Global agent setup instructions are not a runtime hook. They cannot expose
  token counts by themselves, and the app must not imply otherwise.
- Runtime hook input contracts differ by tool and must be handled explicitly.
  The receiver must not infer token usage merely because a hook process ran.
- Antigravity/AGY uses a local active importer as the primary collection path.
  Spill setup must remove managed AGY `PostInvocation` entries instead of
  installing hook-based metering, because real AGY turns can skip hooks, run
  hooks with empty stdin, or run hooks without exact token fields. A hook command
  log or permission prompt is therefore misleading setup evidence, not a
  reliable metering path.
- Antigravity/AGY exact token counts may arrive through the active importer
  only. The importer may read known AGY conversation metadata records
  read-only, but must store only safe shape booleans plus usage numbers, never
  raw environment values or content-like fields.
- AGY metadata field numbers used by the active importer are observed local
  implementation details, not an AGY public protobuf contract. If AGY changes
  those shapes, the importer must skip unsupported records or wait for an
  explicit parser update; it must not infer token counts or labels from
  content.
- Grok Build uses a native active importer (`TokenUsageGrokImporter`) and no
  Spill hook. Grok persists exact per-session, per-turn usage in
  `~/.grok/sessions/<url-encoded-cwd>/<session-id>/usage.json` (`$GROK_HOME`
  overrides `~/.grok`): `{sessionId, updatedAt, session, turns[]}` with
  `turnNumber`, `endedAt`, `inputTokens` (includes `cachedReadTokens`, so
  `totalTokens = inputTokens + outputTokens`), `outputTokens`,
  `reasoningTokens`, `primaryModelId`, and per-model `modelUsage`. The importer
  re-reads a ledger only when its size or modification time changes, emits one
  event per turn and model with span `span_grok_` + hash(session, turn, model),
  and re-emits that span only when Grok rewrites the counts (the store upserts
  `grok` rows). Child sessions listed under a parent's `subagents/*/meta.json`
  and turns a fork inherited before its `summary.json` `created_at` are
  skipped so parent ledgers are not double counted. Cost ticks, prompts,
  transcripts and paths are never stored. State lives in
  `token-metering/session-state/grok-active-importer-state.json` keyed by a
  hash of the session id.
- Claude Code Stop hooks use a separate contract. The expected stdin payload is
  a safe object with `transcript_path`; the adapter may read exact numeric usage
  from that transcript but must not store transcript paths or transcript
  content. Empty stdin, no assistant usage, zero tokens, or no new token delta
  go to `claude-last-empty.json`; invalid payloads, missing transcripts, or read
  failures go to `claude-last-mismatch.json`; successful enqueue goes to
  `claude-last-success.json`.
- The Python Claude adapter shares one lazy, in-memory safe-label timeline
  snapshot across the events and subagent files of a single invocation. It
  streams and validates the timeline once, sorts by update time, and preserves
  inclusive validity windows and the first active row for equal update times.
  A later invocation reloads the timeline; no persistent cache or polling path
  is added. Missing/invalid labels leave exact usage collectible with fallback
  classification.
- Python transcript cursors stop before an unterminated record whose JSON or
  UTF-8 is incomplete. Complete JSON without a final newline remains supported;
  malformed terminated rows may advance the cursor. A size check skips opening
  an unchanged transcript. Persistent turn indices, span identity, raw totals,
  and accounting sidecars remain unchanged.
- Every Python Stop invocation checks child usage independently of the main
  transcript result. Discovery supports both the session-stem `subagents/`
  directory and the legacy sibling layout, without a date lookback; opaque
  child-session cursors prevent repeated enqueue. Parent no-delta diagnostics
  describe the main transcript specifically, rather than implying that the
  entire invocation lacked child usage.
- The collection coordinator retains one native Claude importer for its
  lifetime and invokes it on the existing serial collection queue. This lets
  content-free in-memory discovery and append-cursor caches survive collection
  cycles without changing the persistent transcript cursor or event identity.
- The retained importer reads the Claude label timeline from an in-memory byte
  offset, parses only complete newly appended JSONL records, and keeps a partial
  trailing record for the next read. File replacement or truncation resets the
  timeline cache before labels are resolved.
- Recursive Claude session discovery keeps a 60-second in-memory file-list
  cache. Known session files still use their persistent byte offsets on every
  collection; only a newly created session file may wait for cache expiry, and
  every cache miss still performs the required full no-lookback discovery.
- Diagnostic files are local-only support state. They may contain fixed
  booleans about payload shape, safe labels, model id, numeric token counts, and
  timestamps, but never raw payload values, prompts, responses, commands, file
  paths, transcript paths, transcript content, repo names, diffs, logs, source
  content, environment values, secrets, run ids, or span ids.
- A one-step setup helper may install bundled adapter scripts and merge known
  user-level hook files for detected tools, but it must be explicit opt-in,
  support dry-run behavior, avoid overwriting unrelated hook entries, and back
  up existing config files before writing.
- Preferences and the local token dashboard may run the bundled setup helper
  directly after an explicit `Install`, `Reinstall`, or `Repair` button click.
  The app must first install or refresh its bundled helper resources, execute
  the helper with `--apply --metering-only`, keep the UI responsive, and expose
  a safe success or actionable failure state. Metering-only mode installs exact
  collection adapters and runtime settings but does not add the shared runtime
  instruction or runtime instruction bridges. It must preserve existing bridges
  and workflow integrations and must not run setup automatically on view
  appearance, dashboard refresh, app launch, or instruction copy.
- The setup action label is derived from app-owned setup installation state.
  Setup presence and helper exit success are configuration evidence only; they
  are not evidence that a real Codex, Claude, or Antigravity/AGY turn recorded
  exact tokens.
- The default public setup helper mode must install the canonical agent
  instruction at `~/.spill/runtime-instruction.md` with owner-only permissions.
  Runtime-specific
  user instruction files are discovery bridges only and must not contain a full
  duplicated Spill instruction.
- The Codex bridge targets `~/.codex/AGENTS.override.md` when that file already
  exists, otherwise `~/.codex/AGENTS.md`. The Claude Code bridge imports the
  canonical file from `~/.claude/CLAUDE.md`. The Antigravity/AGY bridge points
  to the canonical file from `~/.antigravity/AGENTS.md`.
- Instruction bridge writes must be idempotent, preserve unrelated user text,
  keep one managed Spill block per target, and back up a changed existing file.
  Reinstall consolidates all complete managed blocks, retaining intervening
  personal rules. Unmatched or nested markers fail without rewriting that file.
  Unmarked inline instruction copies are removed only when the normalized body
  exactly matches the canonical source or a recognized shipped legacy digest;
  custom bodies and the separate local display-name preference remain intact.
  The short pointer permits session guidance reuse while preserving the per-turn
  fallback label handoff. Metering-only setup never compacts instruction files.
- Normal app startup refreshes already-installed adapter/helper resources and
  the existing shared instruction from the current bundle. It does not install
  missing hooks or migrate runtime bridges; those require explicit setup.
  Smoke-test startup skips this refresh so fixture verification cannot replace
  the user's installed adapters or shared instruction.
- Setup helper output, setup UI, and copied agent-facing install prompts must
  disclose that known local JSONL, transcript, or metadata stores can be read
  locally only for exact token metadata, and must repeat that content-like
  fields are not stored or uploaded.
- A user request to install, apply, fix, or verify Spill token metering counts
  as opt-in for the one-step helper to install all detected supported adapters
  and merge known user-level hook configs in one pass. The agent-facing prompt
  must not make users copy or install Codex, Claude, Antigravity/AGY, and
  OpenAI adapters separately.
- Workflow hook installation is a separate user-selected action. The helper may
  write a selected `.agents/hooks.json` or equivalent workflow hook file only
  when the path is passed explicitly by the user or a trusted workflow setup.
- Preferences and the local dashboard must expose workflow-aware setup as a
  copied instruction separate from basic installation. That instruction treats
  the current directory as the workflow root, asks the user to relocate when it
  is not the owning directory, inspects only that root for trusted workflow
  entry points, and must not scan unrelated directories for possible workflows.
- Existing workflow scripts that expose safe reusable labels should pass those
  labels to adapters through exact hook payload fields, flags, or environment
  variables. Adapters must not read prompts, commands, logs, diffs, source, or
  transcript text to recreate the workflow stage.
- Static hooks that cannot receive dynamic payload fields or environment
  variables may read a short-lived label context file written by an agent or
  trusted workflow. That file may contain only `ai_tool`, `task_type`, `stage`,
  `updated_at`, and `expires_at`; adapters must ignore expired,
  tool-mismatched, or unsafe slugs.
- Supported detailed labels should include common implementation and agent
  workflow categories such as `code_review`, `review_response`, `git_commit`,
  `commit_message`, `pull_request`, `workflow_setup`, `build_verification`,
  and user-defined safe reusable slugs.
- Prompt-driven agents must never inspect local logs, transcripts, shell
  history, repository files, or hidden state to reconstruct token usage.
- A user-installed local importer is a separate runtime adapter, not an agent
  prompt behavior. Importers may read only known exact token-usage records and
  safe runtime metadata from supported local tool stores. If the only available
  exact usage record lives in a local transcript-like file, an adapter may parse
  only the numeric usage object and safe opaque runtime metadata from that file;
  it must not inspect content, commands, paths, diffs, logs, or source text, and
  must not infer `task_type`, `stage`, or display names from transcript steps or
  message text. For Codex, the importer runs on demand from a trusted hook or
  workflow, reads recent `~/.codex/sessions/**/rollout-*.jsonl` files, and
  parses only `event_msg/token_count` usage records plus safe opaque
  session/model metadata. It must enqueue one event file per imported span and
  must not parse or store prompts, assistant responses, commands, file paths,
  working directories, diffs, terminal output, source content, environment
  values, or secrets.
- Codex importer spans are deduplicated with opaque hashes and stored as
  `ai_tool = codex`, `artifact_id = artifact_codex`, and `project_id =
  project_global` local events. Spill settings decide whether and how local
  aggregates sync later.
- Antigravity/AGY importer spans are deduplicated with opaque hashes and stored
  as `ai_tool = antigravity`, `artifact_id = artifact_global`, and
  `project_id = project_global` local events. The importer scans recent AGY
  conversation metadata records read-only and extracts only exact numeric usage
  fields, safe model ids, and opaque conversation or generation ids. It must not
  store prompts, responses, commands, file paths, conversation titles, work item
  titles, logs, diffs, source content, environment values, secrets, raw database
  paths, or arbitrary transcript content. It writes local-only aggregate
  diagnostics such as `antigravity-active-importer-last.json` so support can
  distinguish "no source", "no exact fields", and "events imported" without
  storing private payload values.
- Local token metering data has not shipped as a compatibility-boundary product
  feature. During development, existing experimental token rows, diagnostics,
  importer cursors, and adapter caches may be reset, rebuilt, or reimported
  when the schema or runtime source changes. This does not loosen the privacy
  boundary: adapters still must not inspect content-like fields or estimate
  usage.
- The local app always reads the app-owned local store. UI must not imply that
  metering starts only after pressing a local check button.
- The dashboard may filter Work Items by opaque `project_id` values so local
  work can be grouped without exposing paths or names. `project_global` is the
  unassigned bucket. Display labels must be derived from short opaque ids only.
- Dashboard filters must be deterministic navigation controls. Period, tool,
  and folder filters apply before charts and Work Items are built; folder
  filters sort by their safe display labels, not token volume.
- A local dashboard self-test may enqueue one synthetic `local_only` event
  through the local queue. The event must be clearly identifiable as self-test
  data with opaque ids, safe enum labels, and numeric buckets only. It must be
  treated as optional diagnostics and must not read prompt text, commands, file
  paths, logs, source, environment values, or secrets.

### ARD-005F: Standalone Spill Glance Is Retired

Decision:

Spill does not create or maintain a standalone always-visible Glance panel. The
former `Sources/Spill/Glance` boundary, AppDelegate lifecycle wiring,
Preferences route, dashboard toggle, persisted setting readers, and
`TokenUsageDashboardStore.glanceSummary` companion are removed. Legacy local
defaults and frame metadata are ignored rather than destructively migrated.

The menu-bar AI/System status, compact Spill Panel, dashboard helper, and
`TokenUsageDashboardStore.panelSummary` remain independent supported
boundaries. Removing the standalone widget adds no replacement timer,
collector, SQL summary, notification bridge, helper process, network request,
sync payload, or upload path.


### ARD-006: Permission Boundaries

Decision:

Permission-dependent features must degrade cleanly.

Permissions:

- Accessibility: active window movement only.
- Screen Recording: unused; no request API, diagnostic, or setup route.

Rules:

- Request Accessibility only from a window action or explicit window-control
  permission setup. Opening the panel, refreshing data, onboarding, AI usage,
  system status, and Caffeine do not require permission.
- Preferences explains the window-control purpose and shows its permission state.
- Permission-denied window actions return an explicit result without disrupting
  other panel sections.
- Do not revoke existing macOS grants or wipe unrelated settings during removal.

### ARD-006A: Web Portal Roles And Admin Authorization

Decision:

The web portal uses two product roles for the first account-backed release:

- `admin`: an administrator who is also a normal user.
- `user`: a normal end user.

Role-aware navigation and route guards are presentation behavior only. The
trusted authorization boundary is Supabase RLS and the `private-usage-relay`
Edge Function, which must derive the actor from a verified Supabase Auth session
or a write-only Spill device credential. The browser must never be trusted for
role, account id, user id, device ownership, or admin status.

Rationale:

Admin users need operational menus that normal users should not see, but hiding
a menu does not protect data. The same role model must therefore be represented
in product UI, database policy, and relay authorization so direct URL access,
browser dev tools, stale role cache, and crafted requests fail at the trusted
boundary.

Data model requirements:

- Store account membership and role in an account-scoped table such as
  `account_memberships` or an equivalent profile/role table.
- Role values are limited to `admin` and `user` for MVP.
- A user may be an admin for one account and a normal user for another future
  account only if account scoping is explicit in every role lookup.
- The first admin is created by an explicit bootstrap path, not by client-side
  self-assignment.
- Role changes require a privileged trusted path and must not be possible
  through direct browser table writes.

Authorization rules:

- UI may hide admin navigation until role state confirms `admin`.
- UI hiding is not authorization; all protected reads and mutations must be
  blocked by RLS or an Edge Function permission check.
- Role checks in the relay must query the server-side role table using the
  verified actor id and account scope.
- Write-only device credentials cannot read account data, read encrypted
  buckets, create device grants, manage devices, or call admin routes.
- Admin mutations must be action-scoped. Prefer checks such as
  `can(actor, "admin.user_role.update", { accountId })` over scattered
  role-name conditionals.
- Admin errors must be redacted and should not reveal private resource
  existence beyond product policy.

Audit requirements:

- Role changes, user administration, device revocation, private upload setting
  changes, and future privileged support actions must write an admin audit row.
- Audit rows may include actor id, account id, action, target id, result,
  reason code, request id, and timestamp.
- Audit rows must not include prompts, responses, commands, file paths, logs,
  diffs, source content, environment values, secrets, raw token events, bucket
  plaintext, local aliases, or service-role values.

Implementation order:

1. Add role/account membership schema and helper functions such as
   `is_account_admin(account_id, user_id)`.
2. Add RLS policies for normal self/account data and admin-only tables/actions.
3. Add relay permission helpers that verify Supabase JWTs and re-check roles
   server-side before admin responses or mutations.
4. Add web viewer state that loads the role from a safe DTO and hides admin
   menus while loading.
5. Add route guards that block direct admin routes for non-admins.
6. Add content-free admin audit logging for privileged mutations.
7. Add tests for unauthenticated, normal user, admin, stale role, direct route,
   direct API call, device credential, and revoked role cases.

### ARD-006B: Hosted Web Source Boundary

Decision:

The open-source macOS app and shared token-only contracts remain in Spill.
The hosted account portal, dashboard, native relay proxy, and Supabase receiver
are owned by `taehwandev/moru-web`. Spill owns the native connection and upload
contract; hosted implementation and deployment wiring remain in the web repo.

Browser-delivered JavaScript and HTML are never a trusted secret boundary. Route
guards and hidden navigation are presentation controls only; every protected
read, mutation, admin response, device action, and account-scoped query must
still be enforced by Supabase RLS or the `private-usage-relay` Edge Function.

Rationale:

Users should be able to inspect and run the Mac app and local token-metering
safety contract. Hosted account surfaces have separate deployment and runtime
owners; that separation does not replace server-side session, role, and account
authorization.

Rules:

- Keep public env templates value-free and never commit hosted secrets.
- Do not rely on minification, route hiding, bundle splitting, or feature flags
  as authorization.
- Public web code may include self-hostable examples only when they do not
  expose hosted deployment internals or privileged behavior.
- Keep shared schemas, DTO contracts, and privacy guarantees documented in the
  public app repo when they affect the open-source app or local metering safety
  contract.
- Protected routes must render only after a signed-in viewer is available.
- Admin routes must render only after the server-provided viewer role confirms
  `admin`.

### ARD-006C: Settings Change Delivery And Per-Window Restore

Decision:

`@Published` publishes in `willSet`, so app-shell subscribers that re-read
`SpillSettings` receive changes on `RunLoop.main`. `HotKeySettingsObservation`
and `MenuBarItemSettingsObservation` own those subscriptions, following
`MenuBarAppearanceObservation`.

`WindowFrameRestoreHistory` keeps frames per window, matched with `CFEqual`.
Each window keeps at most 20 frames and at most 32 windows are retained; the
least recently moved window is evicted first, which bounds entries left by
closed windows. A move whose target is within 2 pt of the current frame records
nothing, and a failed move restores the previous history. Restore availability
follows the focused window at the time the window actions refresh. History stays
in memory only.

Settings impact (delivery fix for the hotkey, window shortcut, menu bar status
item, and Sleep Guard preferences):

- Persistence owner: `SpillSettings`; keys, defaults, and migration unchanged.
- Reading processes: the main app only for these subscriptions.
- Propagation: existing in-process `@Published` publishers, delivered on
  `RunLoop.main`. No new IPC, notification, timer, polling, or network path.
- Refresh and latency: next main run loop turn, without restart or reopen.
- Affected: Preferences (writer), global hotkey registration, and Spill's status
  items, including the clock-adjacent AI glance visibility and Sleep Guard state.
- Not applicable: compact Spill Panel content, separate AI dashboard, web
  dashboard, Private Usage Upload, sync payloads, and agent summaries; they gain
  no new reader and no stored or synced data changes.

### ARD-007: Distribution Model

Decision:

Target Developer ID signed and notarized distribution outside the Mac App Store.

Rationale:

The app requires Accessibility and low-level utility behavior. Mac App Store review and sandbox constraints may limit the product. Direct distribution is more realistic.

Distribution requirements:

- Hardened runtime.
- Developer ID Application certificate.
- Notarization with `notarytool`.
- Stapled ticket.
- DMG or zip release artifact.
- GitHub Releases.
- Sparkle appcast for in-app updates.
- Optional Homebrew Cask.

### ARD-008: Lightweight Feature Store Architecture

Decision:

Use a lightweight unidirectional feature-store architecture for UI-facing app
behavior. SwiftUI views render state and send actions. Feature stores own
state transitions, presentation-ready derivation, and feature-level async
effects. System-specific behavior remains behind adapters, clients, providers,
or AppKit bridge controllers.

The target shape is:

```text
SwiftUI View
  -> FeatureStore.send(Action)
  -> FeatureStore updates State
  -> FeatureStore calls Provider / Service / Adapter
  -> Adapter talks to public macOS APIs
```

Rationale:

Spill has several external event sources: the menu bar trigger, global
shortcuts, Accessibility permission state, status polling, window
movement, power assertions, and app/window lifecycle notifications. Plain MVVM
would likely push too much system coordination into view models. A full Redux,
TCA, or global reducer architecture would add more ceremony than the app needs.

This project should keep the React-style benefits that matter:

- UI is a pure function of observable state where practical.
- User and system events enter through explicit actions.
- Async work is launched and cancelled by the owning feature store or
  coordinator.
- AppKit and Accessibility details do not leak into SwiftUI views.

This project should avoid:

- a single global `AppState`;
- a single global `Action` enum;
- reducer framework dependencies unless the app grows enough to justify them;
- putting `NSPanel`, `NSStatusItem`, `AXUIElement`, `IOPMAssertionID`, or
  `NSWorkspace` details directly in SwiftUI views.

Naming rules:

- `FeatureState`: plain value model for rendering and availability state.
- `FeatureAction`: user or system event accepted by the feature.
- `FeatureStore`: `@MainActor ObservableObject` that owns published state and
  handles actions.
- `Provider`: reads or transforms domain/system information into plain models.
- `Adapter` or `Client`: wraps public macOS APIs and side effects.
- `Controller`: reserved for AppKit object lifecycle, delegates, or system
  APIs that require reference semantics.
- `Coordinator`: reserved for wiring timers, notifications, shortcuts, or
  cross-feature event streams.

Implementation rules:

- `AppDelegate` should become the composition root and lifecycle entry point,
  not the owner of feature orchestration.
- SwiftUI views should avoid deriving feature state directly from multiple
  stores, settings, or providers. That derivation belongs in a
  feature store or presentation model.
- Stores may depend on providers and adapters, but providers must not depend on
  SwiftUI or AppKit view types.
- Providers and planners should return plain `Sendable` models where possible.
- AppKit bridge controllers may keep owning `NSPanel`, `NSStatusItem`, and
  window delegate behavior, but should receive feature stores, state, or
  closures instead of embedding business rules.
- AppKit window controllers must stop window-scoped work when a window closes.
  `PreferencesWindowController` releases its hosted SwiftUI content and
  window-scoped observations on close, then recreates them on the next show so
  preview animations cannot retain a hidden view tree.
- Permission-required, unavailable, disabled, success, and failure states must
  be represented explicitly in feature state or action results.

Migration order:

1. Introduce `PanelState`, `PanelAction`, and `PanelStore`. Move panel display
   derivation out of `SpillBarView`.
2. Slim `AppDelegate` into app startup, environment construction, and lifecycle
   forwarding.
3. Keep `SpillPanelController` and `StatusItemController` as AppKit bridge
   controllers, but move feature policy out of them.
4. Wrap Accessibility, focused-window movement, status item hosting, panel
   hosting, workspace reads, and power assertions behind adapters or clients.
5. Consolidate status and action provider registration so new providers can be
   added without special-casing panel composition.
6. Add focused store tests for state transitions and keep pure planner/provider
   tests for system-independent logic.

## Module Boundaries

### Source Layout

Swift source files are grouped by responsibility under `Sources/Spill`:

```text
Sources/Spill/
├─ Accessibility/
├─ App/
├─ MenuBar/
├─ Panel/
├─ Providers/
├─ Preferences/
└─ Settings/
```

Keep future source files inside the closest responsibility folder. Create a new folder only when a feature has a durable ownership boundary that does not fit the existing layout.

### App Shell

Owns:

- `AppDelegate`
- preferences window
- app lifecycle

Must not own:

- provider business logic
- Accessibility window implementation details
- system metric collection details

### Menu Bar

Owns:

- status item trigger
- notch geometry

Must not own:

- panel visual composition
- preferences UI
- provider business logic

### Panel UI

Owns:

- layout
- visual style
- section composition
- click affordances

Must not own:

- metric polling
- AX implementation
- window management implementation

### Providers

Own:

- collecting state
- converting state into compact display models
- failure/unavailable messages
- provider model and protocol contracts

Provider output should be plain models that SwiftUI can render.

### Action Execution

Owns:

- window action execution

Must return explicit results:

- success
- unavailable
- permissionRequired
- unsupported
- failed(message)

## Proposed Data Models

```swift
struct SpillStatusItem: Identifiable, Hashable {
    let id: String
    let title: String
    let value: String
    let symbolName: String?
    let state: SpillStatusState
}

enum SpillStatusState: Hashable {
    case normal
    case active
    case warning
    case unavailable
}

struct SpillAction: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String?
    let symbolName: String?
    let iconData: Data?
    let kind: SpillActionKind
}

enum SpillActionKind: Hashable {
    case window(WindowActionKind)
}
```

## Implementation Notes

### System Metrics

Likely APIs:

- Memory: `host_statistics64`
- CPU: `host_processor_info` or sampled process/system counters, presented by
  default as a multicore/system-wide value
- Battery: `IOPSCopyPowerSourcesInfo`
- Network: `NWPathMonitor` plus optional byte counters later

Keep sampling cheap and cache snapshots. `SystemStatusStore` gathers one
complete next status snapshot and publishes it atomically once per refresh;
individual metric and history assignments must not emit separate SwiftUI
invalidations for the same sample.
Do not expose user-facing CPU calculation mode selection until a future PRD
defines why users need to choose a different mode.

### AI Status

MVP detection:

- Codex:
  - process detection
  - optional local config/session files if stable
- Claude:
  - process detection
  - version and model hints only when exposed by safe local command output or
    process arguments
- Antigravity/AGY:
  - process detection
  - version and model hints only when exposed by safe local command output or
    process arguments

The production `AIStatusStore` selects only these three supported dashboard
tools. Direct OpenAI API configuration is not displayed by this surface and
does not trigger its discovery, process-list, version, or model probes. Stored
events with a retired tool label and their rollups remain stored; legacy Ollama
payloads decode as unknown. Other unsupported incoming labels are rejected.
With all three supported tools disabled,
the status provider receives an empty enabled set and does not launch `ps`.

The dashboard renders supported agent cards in canonical Codex, Claude Code,
and Antigravity/AGY order, minus the user's hidden tools. The compact panel
keeps only the AI header and token summary, without a per-tool card row.
The sparse provider result remains the source for actual installation and
process detection, while `AIStatusStore` projects that state onto the stable
presentation list. A missing runtime therefore keeps a neutral display card but
does not become installed for Setup or history import.

Model and version labels are best-effort metadata. Spill should not inspect chat
transcripts, private session stores, or secret-bearing config files to infer an
AI session's exact model.

No external network calls by default.

### Window Actions

Use Accessibility to get focused app/window and set `AXPosition`/`AXSize`.

Store previous frame per window identifier when possible. If a stable ID is unavailable, store the most recent active-window frame as best-effort.

## Key Risks

- Window movement can fail for special windows.
- AI tool state may be hard to infer consistently.
- Direct distribution needs signing/notarization setup.

## Risk Mitigations

- Show best-effort labels.
- Provide fallback actions.
- Keep permissions transparent.
- Avoid overpromising in README and UI.
- Write provider tests around model transformation where possible.
- Prefer manual verification scripts for macOS integration behavior.

## Update Preferences And Dashboard Continuity

Sparkle 2.9.2 owns automatic-check/download persistence and consent. Preferences
uses its main-thread properties and KVO, without duplicate SpillSettings keys or
another timer. Defaults and prior opt-in survive unchanged. Changes affect
Preferences and the main updater immediately; compact panel, clock glance, web,
private uploads and agent summaries do not consume these settings. The helper
does not run an updater.

Update relaunch writes a timestamped one-shot request when a dashboard is open.
Main launch consumes it, and the dashboard restores its persisted local filter
state. Requests expire after ten minutes. Frame autosave remains AppKit-owned;
normal app termination still closes the helper. Filter metadata stays local,
uses the existing shared defaults suite, and never enters usage events or sync.

Preferences retains the Stitch screen 1c917f2e89a2420994f59abf1134f340 sidebar
and cards: Startup maps to grouped General controls; Updates maps to Sparkle
controls. Token display options precede optional setup/history/privacy disclosure
groups. Existing features and stored settings remain available. Dashboard Beta
is independent of experimental Limits. Verify toggles, restoration expiry and
filters with focused tests, then render the actual Preferences and dashboard.

## Settings Structure And Impact Map

### Live menu bar appearance and upload-consent propagation

The existing `SpillSettings`/typed keys remain the persistence owner. Defaults,
stored names, and environment-scoped upload consent are unchanged. Preferences
write these values in the main process; the helper keeps its own settings object.

`MenuBarAppearanceObservation` owns Combine observation for menu bar appearance,
including animation, text size and bold text. It delivers on the next main
run-loop turn, after `@Published` will-set emission and did-set persistence.
`AppDelegate` retains the cancellable and refreshes the existing controller;
trigger-style and token-display side effects remain in the same owner. The
existing animator starts/stops during refresh even when no status timer runs.

The dashboard process bridge observes upload environment and consent, flushes
the writer's defaults, then posts one grouped settings key through the existing
distributed notification transport. The helper reloads environment first and its
scoped consent next, then its published state invalidates the existing badge.
Full settings notifications also reload this group. Delivery is the next main
run-loop turn plus IPC dispatch, without restart, reopen or manual refresh.

Impact: Preferences are affected writers; the separate AI dashboard is affected
by upload consent/environment only; the clock-adjacent glance is affected by
menu bar typography and the trigger by animation. The compact panel shares the
main settings instance but gains no new upload state or typography behavior.
Web/Private Usage Upload payloads and agent summaries are not affected: the
existing main uploader remains the sole network owner, and presentation settings
stay local. No recurring timer, polling, collector, request or settings-sync path
is introduced.

Verification uses two already-existing settings objects and the actual
notification handler, plus post-assignment appearance callbacks, rapid changes,
cancellation and controller animation with optional values disabled. Bundled
panel/helper rendering and the full Swift suite cover integration.

### Existing settings structure

Persistence owner: `SpillSettings` only. Every setting is a `@Published`
property that persists through a typed `SettingKey` and loads once at init through
the same key. A key carries the stored name, the default, and the normalization
for out-of-range or unknown stored values, so decoding is total. Domains keep
their keys, migrations, and logic in `SpillSettings+<Domain>.swift` (General,
SleepGuard, PanelStatus, MenuBar, Shortcuts, TokenMetering, SharedDefaults). Stored
key names never change; renaming a property is free, renaming a key resets that
setting for existing users, and `SettingKeyTests` pins every name.

Defaults and migrations: unchanged. One-time migrations (sleep-guard display-awake
default, Network and GPU panel modules, legacy window shortcuts, per-item menu bar
styles) run inside the domain loaders with their existing flags.

Retired without replacement: `showPowerFooter`, `tokenUsageBridgeEnabled`, and
`statusModuleOrder`. Nothing read them; the bridge is enabled by smoke mode and the
`SPILL_TOKEN_USAGE_BRIDGE_DISABLED` environment variable. `launchAtLogin` is no
longer persisted: the system login-item state is the source of truth and the stored
copy was never read. Old stored values remain inert and are not cleaned up.

Renamed properties (stored keys unchanged): `panelStatusValueBold`,
`panelStatusFontDesign`, `panelStatusValueFontSize`; `panelSectionSpacing` is
unchanged. Properties with no Preferences control by design: `refreshInterval` and
`tokenUsageShowAdvancedTools`.

Preferences layout: one folder per tab (General, MenuBar, TokenMetering,
WindowManagement, StatusCaffeine, Developer) beside shared Components, Legal, and
Localization. Tabs are the `PreferencesTab` enum; its raw values are the identifiers
other processes already send to open a tab. The menu bar token display choice
(`menuBarTokenDisplayMode`: today only, total, both, auto-cycle) moved from the
Token Metering tab to the Menu Bar tab, shown while the AI clock-area item is on.

Reading processes: unchanged. The main app reads settings in process; the
standalone dashboard helper reads the same shared defaults suite and uses the
existing distributed-notification bridge for AI tool visibility. No new timer,
collector, polling, network, or sync path is introduced.

Affected surfaces for the moved AI setting: Preferences (control relocated; the
setting and its key are unchanged) and the clock-adjacent AI glance (consumes the
mode). The compact panel AI summary shows the mode label and is unchanged. Not
applicable: the separate AI Token Metering dashboard helper, web dashboard, Private
Usage Upload, sync payloads, and agent summaries, because none consumes it.

### ARD: AI Dashboard Sidebar Layout

Decision: the standalone dashboard uses a sidebar (period total, tools, limits,
local utilities), a main workspace (period controls, headline, trend, breakdown,
Work Items), and a detail column that exists only during a Work Item selection.

The breakdown sections are all expanded and stack above Work Items. The view
measures only the scroll viewport size and the Work Items list top (both
independent of the list length) to pick column counts and the collapsed Work
Item count; no store read, timer, or setting is involved.

Data flow is unchanged. `TokenMeteringDashboardView` keeps the lifecycle owners
(limit change notification, panel-summary publisher, settings observers, AI tool
visibility observer) and passes existing stores to presentation-only sections.
`TokenMeteringDashboardHeadline` derives the headline title from the applied
snapshot selection. The sidebar total and tool shares come from the existing
tool filter projection, which gains display values and adds no query. The setup
state is read through the injected `TokenMeteringSetupActionStore` (default
`.shared`). No new timer, polling loop, query, collector, network request, or
sync path is introduced.

Settings impact: no setting is added or changed. Readers and transport of
existing settings are unchanged.

1. Preferences: **not applicable** — no control changes.
2. Main-process compact Spill Panel: **not applicable** — shares no view with
   this layout.
3. `Spill - AI Token Metering` dashboard helper: **affected** — layout only;
   language, input scope, onboarding preview, and tool visibility still apply
   live.
4. Clock-adjacent menu bar glance: **not applicable** — no shared view or value.
5. Web dashboard, Private Usage Upload, sync payloads, agent summaries:
   **not applicable** — stored and uploaded data are unchanged.
