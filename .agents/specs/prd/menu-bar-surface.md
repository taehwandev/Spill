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
  item. Users can choose from eight trigger marks: four full-color kittens
  (Cream that tilts its head and blinks, Ginger that waves a paw and blinks,
  Gray that yawns and naps in a loaf, and Calico that crouches and wiggles its
  tail), the brand droplet, and three monochrome silhouette characters (a
  sitting cat, a bunny that flops one ear, and a fish that swishes its tail).
  - Color kittens render as non-template color images up to `26 × 18 pt`,
    staying legible in light, dark, and pressed menu bar states. Wider kitten
    triggers preserve vertical alignment, spacing, and click hit targets beside
    Caffeine, text metrics, and sparklines.
  - The droplet and monochrome silhouettes keep their existing square size and
    rendering (the monochrome silhouettes tint to the menu bar like SF Symbols).
  - Fresh installations default to Cream (K1). Existing installations without a
    saved trigger choice keep the droplet. Unknown and retired (`cat`,
    `liquid`, `symbolized_s`) stored values continue to normalize to the
    droplet.
  - Color kittens animate at 12fps and do not reassign the status item image
    (and sleep their frame timer) during idle/rest frames identical to the
    previous frame. The monochrome cat sways its tail continuously, faster as
    combined system load rises; the droplet, bunny, and fish move during short
    animation bursts. All looping and scheduled triggers pause while displays
    sleep or the login session is inactive, and every trigger stays still when
    the Spill animation setting is off.
- Menu Bar Preferences presents a single live menu bar preview (using real menu
  bar colors and animation speeds) and a 4×2 visual icon card gallery showing
  each icon's artwork and name, both border and checkmark selection indicators,
  hover/selected-only animation, keyboard arrow navigation, and VoiceOver
  labels.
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
- All eight trigger icons (four color kittens up to `26 × 18 pt`, droplet, and
  three monochrome silhouettes) render cleanly in light, dark, and pressed menu
  bar states without misaligning or shifting hit targets of adjacent Caffeine,
  text, or chart chips.
- Fresh installations default to Cream (K1), existing installations without a
  saved trigger selection remain on the droplet, and retired or unknown raw
  values normalize to the droplet.
- Color kittens do not reassign status item images during identical rest/nap
  frames and pause on display sleep, session resign, or when Spill animation is
  off.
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
- Verify fresh-install versus existing-install trigger default selection, raw
  value normalization, color/size/loop seam invariants, and idle-frame redraw
  suppression for K1–K4.
- Visually inspect rendered Light/Dark Korean Menu Bar Preferences and live
  menu bar strips with K1–K4 for clipping, overlap, blur, and alignment.
- Compare live CPU with one and three displays before claiming the reported
  multi-display performance regression is resolved; offscreen rendering tests
  alone do not prove that result.
