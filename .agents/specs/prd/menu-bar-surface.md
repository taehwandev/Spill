# Menu Bar Surface PRD

## Document Contract

- Status: active
- Audience: product, design, engineering, and QA
- Purpose: define Spill's own menu bar trigger and glance surfaces
- Source of truth: this document owns Spill-created menu bar status items
- Related: [Spill PRD index](../prd.md), [Spill ARD](../ard.md),
  [Quick Actions And Window Management](quick-actions-and-window-management.md)

## Boundary

This document owns Spill's trigger and status values. Spill does not discover,
invoke, or pin third-party menu bar icons on any supported macOS version.
The quick-actions PRD owns that removal boundary and retained window controls.

## Requirements

- A small fixed-width Spill icon appears in the menu bar as the primary Main
  item. Users choose one of four monochrome cats: a mochi loaf (default), a
  plump back view that sways its tail, a big stretch, and a paw wash.
  - Every cat is a 23×18pt template image that takes the system label color in
    light, dark, and pressed menu bar states, at the same width and click target,
    with its own pixel-fitted bitmap for 1x displays.
  - New installs default to the mochi loaf. Saved choices from the replaced set
    move over (sleeping → loaf, strolling → stretch, peeking → paw wash, line →
    back view); older and unknown values resolve to the loaf. The stored value
    is rewritten.
  - A cat moves for 0.6 seconds and then rests for 15-19 seconds, changing the
    image fewer than 47 times a minute. While it rests no frame timer runs and
    the status item image is not reassigned. System load does not change the
    motion.
  - Motion stops while displays sleep or the login session is inactive, and the
    cat stays still when the Spill animation setting is off.
- Menu Bar Preferences presents a single live menu bar preview (using real menu
  bar colors and animation speeds) and one row of four cat cards showing each
  cat's artwork and name, both border and checkmark selection indicators,
  hover/selected-only animation, left/right arrow navigation, and VoiceOver
  labels. The selected cat's description appears below the row.
- By default, enabled menu bar values render in one horizontal status item with
  the Spill trigger, preserving the classic compact menu bar presentation.
- Compact rendering and functional group splitting are independent Preferences
  options. Users may opt into tighter icon/value rendering, separate Main/System/AI
  menu bar items, both, or neither.
- In split mode, the groups are:
  - Main: Spill trigger plus optional Caffeine state.
  - System: CPU, memory, and optional network glance values.
  - AI: local token/AI glance value.
- CPU, memory, and Network each expose an independent Off, Text, or Chart mode.
  Text shows the current numeric value, while Chart replaces that value with a
  framed history chart that includes a visible background, guide, and area fill.
- CPU, memory, and optional Network charts support both horizontal and vertical
  clock-area layouts.
- Network is available as a default-off clock-area option. Text mode shows its
  receive and upload rates; Chart mode uses distinct RX/TX traces with shared
  recent-peak scaling so low traffic remains visually meaningful.
- Menu bar graphs reuse the system status store history and refresh cadence;
  they do not create independent timers, probes, or permission requirements.
- Animation, text size, bold text, and other menu bar appearance changes apply
  after the setting is saved, without waiting for a status tick. Animation can
  be stopped or restarted while the panel is closed and all status values are off.
- Rendering status items on multiple displays must not feed appearance or
  layout changes back into continuous redraws. Read-only metric text keeps the
  same typography, semantic colors, accessibility, and hit targets across
  display appearances.
- Existing global Text/Chart preferences migrate to each graph-capable metric;
  new installations keep CPU and memory on Text while Network remains Off.
- Caffeine is part of the main menu bar surface, not a standalone status group.
  When compact split mode is enabled, it may appear as a small badge or active
  state on the Spill trigger, with detailed remaining time available in tooltip
  or panel UI.
- Left click toggles Spill Panel.
- Right click or Control-click opens a native menu with:
  - Show/Hide Spill Panel
  - Open Spill - AI Token Metering
  - Refresh
  - Check for Updates
  - Preferences
  - Quit
- No spacer-based layout manipulation.

## Acceptance

- The default menu bar presentation remains a single horizontal item unless the
  user enables split groups.
- In split mode, the Main trigger remains small and visually distinct from
  optional System and AI status values.
- All four cats render cleanly in light, dark, and pressed menu bar states
  without misaligning or shifting hit targets of adjacent Caffeine, text, or
  chart chips.
- New installs resolve to the mochi loaf, and saved values from earlier styles
  follow the migration above.
- A resting cat has no frame timer and no status item image reassignment; motion
  pauses on display sleep, session resign, or when Spill animation is off.
- Compact icon/value rendering never becomes the default solely because the menu
  bar is crowded; it is controlled by the compact display option.
- Caffeine state does not consume a standalone status group.
- Off, Text, and Chart are independently selectable for CPU, memory, and
  Network. Text and Chart are mutually exclusive within each glance chip.
- Chart mode has a visible frame and guide and remains legible in both horizontal
  and vertical layouts.
- Network remains disabled by default, can be enabled from clock-area status
  Preferences, and distinguishes receive from upload in both text and chart modes.
- Accessibility labels and tooltips communicate metric values without relying
  on graph shape or color alone.
- Local token usage appears inside the panel AI section.
- No invisible, spacer, or oversized status items are created.
- The app remains usable when the menu bar is crowded, subject to macOS status
  item limitations.

## Verification

- Verify single-item and split-item modes independently from compact rendering.
- Verify graph-capable settings migrate without enabling Network by default.
- Verify status chips reuse existing provider history and do not add timers.
- Verify repeated light/dark display snapshots preserve text metrics, chip
  frames, and hit targets without entering `NSTextField` control layout.
- Verify appearance callbacks observe the newly saved values, including rapid
  changes and cancellation; animation toggles work with no periodic status timer.
- Verify default and earlier-value migration, template rendering, rest-pose clip
  boundaries, timer shutdown while resting, the motion share and image change
  rate, canvas clipping, and the 1x bitmap.
- Visually inspect rendered Light/Dark Korean Menu Bar Preferences and live
  menu bar strips with all four cats for clipping, overlap, blur, and alignment.
- Compare live CPU with one and three displays before claiming the reported
  multi-display performance regression is resolved; offscreen rendering tests
  alone do not prove that result.
