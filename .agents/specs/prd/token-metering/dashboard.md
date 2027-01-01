# Token Metering Dashboard PRD

## Document Contract

- Status: active
- Audience: product, design, engineering, QA, and support maintainers
- Purpose: define token usage presentation across local dashboard surfaces
- Source of truth: this document owns token dashboard UX and presentation settings
- Related: [Spill PRD index](../../prd.md), [Spill ARD](../../ard.md),
  [Local Token Collection](local-collection.md), [AI Status](../ai-status.md)

## Tool Visibility And Presentation Requirements

- The Preferences "AI tool visibility" list must always offer Codex, Claude
  Code, and Antigravity/AGY show/hide toggles by default. It must not depend on
  local runtime installation, Spill setup files, adapter hooks, importers, or a
  prior Spill installation.
- The AI tool toggle controls both presentation and Spill-owned runtime activity
  for that tool. Turning it off hides its dashboard and compact-panel content,
  excludes it from menu-bar token totals, and stops new status probes, local
  collection, and passive limit capture for that tool. Stored records remain
  available when the tool is turned on again. The toggle never terminates the
  AI tool's own process.
- Runtime installation and adapter connection state remain available through
  Setup and history-import UI.
- Visible agent-status cards keep the canonical order Codex, Claude Code, then
  Antigravity/AGY on every refresh. Detected runtime status replaces the
  matching neutral display state by tool identity and never reorders the cards.
- Display-only agent states must not be treated as runtime installation
  evidence. Setup, adapter diagnostics, and history-import availability use the
  raw detected-runtime state.
- The local dashboard groups usage into human-readable Work Items derived from
  safe labels, not raw run ids.
- Work Items may be scoped by opaque local folder/project ids. UI labels use
  short opaque labels such as `Folder abcd1234`, never real paths, repository
  names, project names, or command-derived names.
- Dashboard period, tool, and folder filters apply to both charts and Work Items.
  Folder filters keep a stable label-based order instead of moving with totals.
- Raw `run_id` and `span_id` values appear only in diagnostics or collapsed
  technical details.
- Local aliases, if supported, are local-only display metadata and do not change
  totals, safe labels, event payloads, or cloud-safe schemas.
- Missing model, source, or latency values are labeled unavailable or
  runtime-total fallback instead of being presented as meaningful zeroes.

## Usage Statistics And Accounting Presentation

- Token usage surfaces treat total tokens, input tokens, output tokens, event
  count, average event size, peak event size, model breakdown, task breakdown,
  stage breakdown, and workflow label coverage as the primary analytical statistics.
- Dashboard surfaces distinguish raw usage totals from accounting buckets and
  workflow labels. Input/output totals answer token direction; task and stage
  answer workflow grouping; accounting buckets explain exact runtime-reported
  input splits.
- If an accounting split is unavailable, input remains valid raw usage and is
  shown as unclassified or unsplit instead of being inferred from content.
- Token detail categories such as system, user, history, repo context, tool
  output, generated output, and unknown are secondary measurement-quality
  statistics and are shown only from exact runtime or adapter counts.
- The `unknown` token detail bucket means exact attribution was unavailable. It
  is not an AI judgment, semantic classification, or proof that user input alone
  consumed those tokens.
- Cost estimates are computed from model-specific pricing and exact accounting
  buckets, not a flat total-token multiplier.
- All cost UI says `Estimated cost`, not billed or actual cost. The web pricing
  catalog is a dated application snapshot reviewed against the official OpenAI
  model pricing (<https://developers.openai.com/api/docs/models> and
  <https://openai.com/index/gpt-5-6/>), Anthropic pricing
  (<https://platform.claude.com/docs/en/about-claude/pricing>), and Google
  Gemini API pricing (<https://ai.google.dev/gemini-api/docs/pricing>). The
  disclosure shows its review date and notes that batch discounts, long-context
  tiers, cache-storage duration, tool fees, taxes, and negotiated rates may
  differ from an invoice. Unknown models show an unavailable estimate rather
  than a fabricated fallback price.

## Usage-Input Scope Setting

- Token Meter settings offer persisted `Include cache` and `Fresh only` choices.
  `Include cache` is the default.
- `Fresh only` changes dashboard KPIs, period totals, AI-tool filters and
  distribution, model and project usage, trends, calendar totals, Work Type,
  Work Step, Work Item totals and shares, the compact panel headline, and the
  clock-area AI token value to exact uncached input plus unchanged output.
- Daily and all-time menu bar modes use the same scope. Input without an exact
  accounting split is not guessed and is not counted as fresh.
- A period comparison uses the same applied input scope as its KPI headline.
  During an asynchronous scope rebuild, both continue to use the previous
  snapshot's applied scope until the replacement arrives.
- The setting includes an accessible information button that explains the exact
  data boundary.
- Changing the scope updates the running main menu bar process, compact panel,
  and separate dashboard helper immediately without restart, reopen, manual
  refresh, or Private Usage Upload sync.
- The scope does not filter raw input accounting, source-detail rows, raw events,
  stored totals, or sync totals. Workflow coverage remains an event ratio.
- The raw input accounting card always shows the complete available
  fresh/cache-write/cache-read/unsplit breakdown and has no scope control.
- The local app scope is a device-local presentation preference and does not
  alter web cost estimates. A web estimator may persist its own cost scope, but
  both modes derive from the complete synced accounting aggregate and provider rates.

## Dashboard UX Requirements

- Default time range is `Today`, with explicit `7 days`, `30 days`, and `All` controls.
- `All` means the whole stored history. Navigating to a previous or next window
  of `All` still shows one calendar year.
- Developer-option "delete current scope" and its preview cover exactly the
  records the screen counts: the same period or day, tool, folder, Work Item,
  and tool visibility. Records of hidden tools are not part of the scope.
- Headline and numbers always describe the same selection. After a period, tool,
  folder, or date change, numbers of the previous selection are not shown under
  the new title: a recently built result appears at once, otherwise numbers are
  placeholders with a loading indicator, or a load-failed note if the read
  fails. Automatic refresh of an unchanged selection never blanks the screen,
  and a late result never replaces a newer selection.
- Default token content includes all first-class local agent tools except those
  hidden by the user's visibility setting, regardless of local installation.
- Installation eligibility is separate from token display. Legacy `unknown`,
  optional OpenAI SDK events, and stored rows for an uninstalled runtime remain
  stored and belong behind diagnostics or an advanced filter.
- The first read answers whether usage was large, whether cost came mostly from
  input or output, which model/tool/work type/stage dominated, and whether
  workflow labels covered the selected records.
- Below the header the window is a sidebar layout. The sidebar (232pt) holds
  the combined total of the chosen period or day, the All entry, one card per
  visible AI tool, and the local utilities (local activity, Agent Connection
  Status, Setup). The main workspace pins the period controls and date picker,
  then scrolls: the headline usage with its period comparison and input/output
  split, the trend (multi-day scopes only), the breakdown, and Work Items across
  the full width. A detail column (304pt) exists only while a Work Item is
  selected; the breakdown then stacks below Work Items.
- The headline names exactly what it counts: the selected Work Item, otherwise
  the selected tool (or all tools combined) with any selected folder, plus the
  period or chosen day. The sidebar total stays the combined total of the period
  or day when a tool, folder, or Work Item is selected. A selected Work Item
  shows no period comparison.
- The breakdown is never hidden behind tabs: Models, Work Type, Work Step, raw
  input accounting, and workflow label coverage are all visible at once, each
  with its own information control. With room, the three ranked lists sit side
  by side; in the narrowed workspace Work Type and Work Step share a row above
  Models. Input accounting and label coverage share the row underneath. The most
  used model in the headline area is titled as such, not as a model breakdown.
- Limits live inside each AI tool card, not in a separate section, so they stay
  visible while the analysis scrolls. Up to three readings are spelled out with
  window label, remaining value, bar, and reset time, never collapsed into
  `+n`. The limit area is its own button, separate from tool selection, and
  opens every reading for that tool with reset times. Codex and Claude keep a
  blank limit line with the empty reason until a reading arrives; AGY shows one
  only after a reading exists.
- The sidebar scrolls when the tool cards and limits exceed the window height;
  utilities stay pinned at its foot. In the period controls, period totals drop
  first when space is short, then the "Aggregation period" label.
- Breakdown lists show their top eight rows, or top five when rows are split by
  tool. Work Items show as many whole rows as the window has room for, never
  fewer than five, in two columns when the workspace is wide. Both expand the
  rest in place with a "Show all" control. A selected Work Item stays listed.
  Share badges are neutral; color stays reserved for tool identity and series.
- A sidebar limit reading is one line when its name, remaining value, and reset
  time fit, and wraps without dropping information when they do not.
- Trend bars are keyboard-focusable buttons. Hovering or selecting a bar shows
  that bucket's totals in the trend header; axis labels thin out instead of
  overlapping.
- The header carries brand, Beta and sync state, and last update time; the
  one-line dashboard description is the brand tooltip, not a header column.
- AI tool cards show usage, share, and limits; last activity is the card's
  tooltip. Running state is a dot and a process-count caption (with an
  accessibility value), and a cloud service badge appears on a card only when
  the provider reports a problem.
- Agent Connection Status shows one compact card per agent with its state and a
  single processes/CPU/memory line. Version, source, and per-process rows sit
  behind a per-agent disclosure.
- Selecting a Work Item opens the detail column; its close control has an
  accessible label and Escape closes it.
- Raw input accounting appears separately from token detail and workflow labels.
  Copy explains that cache discounts and cost weighting belong in cost display,
  not raw storage or default totals.
- The accounting card keeps its information affordance but no display filter.
  The scope control belongs in Settings > Token Meter.
- AI tool cards may show each tool's share of the current All-tool scope, but
  share remains secondary to the tool name.
- When the selected scope mixes more than one AI tool, every Work Type, Work
  Step, and raw input accounting row splits its bar by AI tool tint and lists
  each tool's share of that row, so the Claude/Codex/Antigravity mix is visible
  without switching tools. A single-tool scope keeps the plain row bar. The
  split follows the same usage-input scope as the row total (raw accounting stays
  cache-inclusive), and the SQL and event-based snapshot builds produce the same
  per-tool shares.
- First-class tools use one consistent color identity across panel summary,
  sidebar tool cards, breakdown rows, and process status: Codex teal,
  Claude orange/coral, and Antigravity/AGY blue.
- Tool cards name Antigravity in full as "Antigravity (agy)"; dense detail areas
  below them (distribution rows, per-tool split legends, trend rows) use the
  short "agy", with the full name kept in hover help.
- Summary cards prioritize total, input, output, event count, average event size,
  and peak event size before token detail categories.
- Workflow label coverage appears as a measurement-quality signal. Usage remains
  valid when labels are absent or fall back to `uncategorized/summarize`.
- Work item rows are selectable and update a safe detail panel with totals,
  event count, tool, model, stage, token detail, time range, label source, and
  optional local alias.
- Every summary, Work Item, token detail, model, and technical detail surface has
  an information affordance explaining counted, inferred, and unavailable data.
- Dashboard headers do not repeat counts already shown in metric components.
- Token detail charts are labeled optional detail quality. When most detail is
  unknown, the UI directs users to input/output totals and label coverage.
- Loading, empty, onboarding, and normal states keep the same major layout
  regions so the UI does not jump during refresh.
- UI copy states that exact counts are required and estimates should not be sent.
- The standalone dashboard uses one shared minimum content-size contract of
  `1060×640` for both its AppKit window and SwiftUI root view. An autosaved or
  reopened window must be constrained to that contract before display.
- Window lifecycle code owns automatic dashboard and AI-status refresh work.
  SwiftUI appearance must not start a second copy of the same initial refresh
  or timer loop. A deferred collection request may ask the main app for newer
  local data, but it must not duplicate the initial local-store refresh.
- While the window remains visible, one shared automatic fallback task refreshes
  local AI process status and requests token collection every 30 minutes. It is
  not a live-data polling contract: opening the dashboard and explicit refresh
  remain immediate, while inbox and store-change notifications remain the
  primary path for newly recorded usage.
- Dashboard launch and refresh must not synchronously enumerate running
  applications or rebuild localization bundles on the main actor.
- Periodic refreshes publish dashboard snapshots and AI status arrays only when
  their presentation values change. An identical refresh must not invalidate
  the text-heavy dashboard tree.
- Calendar month navigation updates the heatmap without rebuilding unchanged
  KPI, model, task, stage, trend, or Work Item analytics. A pending scope refresh
  or changed store revision must refresh the latest scope instead of restoring
  older analytics. Superseded month clicks must be discarded before SQL work
  and before publication.
- Selecting a period, calendar day, tool, folder, or Work Item uses database
  aggregates, avoiding raw event hydration even when the selection contains
  most of the history. Memory after clearing a folder or Work Item returns to
  the level of the view it was selected from, and clearing a Work Item shows
  that view at once, even when newer records have arrived since it was read; it
  then refreshes to the latest data, and arriving records must not restart that
  refresh. Day selection retains the existing period, tool eligibility,
  input-scope, comparison, and navigation semantics.
- Calendar heatmaps retain raw-positive days in Fresh-only mode even when the
  exact fresh total is zero. Local day boundaries include DST transitions and
  partial query ranges; hidden tools cannot extend calendar history.
- Interaction regressions use synthetic large histories and report completed
  month/day/tool refresh times separately from fixture creation. Existing exact
  totals and filter results must agree with the bounded event-based reference.
- Expanding Agent Status details must not use a move-based layout transition.
  Opacity-only presentation keeps repeated refreshes from remeasuring the
  expanded text hierarchy through `MoveTransition`.
- A dashboard helper launched by the running main app must never send a
  background LaunchServices reopen request back to that app. A helper launched
  directly may request a nonactivating main-app launch at most once during its
  process lifetime; later collection and status refreshes use notifications
  without reopening the compact panel.

## Acceptance

- The dashboard shows combined usage and filters it by safe AI tool labels.
- Agent-facing and dashboard summaries explain usage primarily through raw
  totals, event size, model, task, stage, and workflow-label coverage.
- Token detail is presented as optional exact detail and `unknown` as
  unavailable attribution.
- Work Item rows update a safe detail panel.
- Leaving the token dashboard open through multiple refresh intervals does not
  reopen the main app's compact panel.
- Leaving the dashboard open through identical refresh intervals does not
  republish unchanged dashboard snapshots or AI status presentation state.
- Leaving the dashboard open retains only one 30-minute automatic fallback
  task for AI status and token collection, and closing it cancels that task.
- Expanded Agent Status details remain responsive during refresh and do not
  install a move-based layout transition.
- The compact panel headline follows the persisted usage-input scope immediately,
  while workflow/detail subtitles and grouped rows remain cache-inclusive.
- Dashboard KPI, period, tool, model, project, trend, calendar, Work Type, Work
  Step, and Work Item values consistently use the selected scope. Workflow
  coverage, source detail, and raw accounting remain cache-inclusive.

## Verification

- Verify supported-tool visibility and canonical ordering independently from installation.
- Verify every scope-sensitive surface updates immediately and consistently.
- Verify raw accounting, storage, and sync remain cache-inclusive.
- Verify loading, empty, onboarding, and normal layouts retain their major regions.
- Verify repeated identical AI-status and dashboard-store refreshes do not
  republish unchanged presentation state.
- Verify the expanded Agent Status detail subtree uses no move-based transition.
- Verify the release-bundled helper with
  `python3 .agents/scripts/workflow.py token-dashboard-render-smoke`. The smoke
  must show the real window, force its first layout/display, confirm content is
  at least `1060×640`, and stay below the local regression budget of `1500 ms`.

## Maturity And Update Continuity

- AI dashboard is Beta; Limits remains separately experimental with last-capture guidance.
- An update restart restores an open dashboard and local filters. View metadata never enters usage events or sync.
- Token Preferences prioritizes display options, with setup/history and privacy in accessible disclosure sections.
