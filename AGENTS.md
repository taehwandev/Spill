# Agent Entry Point

Repo-local Spill instructions remain the source of truth for product direction,
paths, commands, release policy, and macOS-specific constraints.

Runtime-specific routing labels:

- This `AGENTS.md` is the project-root instruction owner for Codex, Claude Code,
  and Antigravity/AGY. `CLAUDE.md` is a thin discovery pointer with only Claude
  runtime notes; do not copy shared guidance into runtime-specific root docs.
- When running Moru Core workflow, preflight, or finish commands from
  Antigravity/AGY, use `SPILL_AI_TOOL=antigravity` or rely on the environment
  installed by Spill token metering setup. Use the current runtime tool label
  for other agents so safe workflow labels land in the correct label context.
- Antigravity/AGY uses the canonical `antigravity` tool label. `agy` is only an
  input alias.
- Antigravity/AGY context verification marker:
  `spill_antigravity_context_v1`.

Runtime metering instruction owner:

- `docs/token-metering/runtime-instruction.md` owns the shared runtime safety,
  label, and explicit local usage-status contracts. Full setup installs it as
  `~/.spill/runtime-instruction.md`; runtime instruction files contain discovery
  bridges rather than independent copies.
- Read the canonical instruction when first needed and reuse it until it is
  known to have changed. This does not change the per-turn requirement: after
  classifying each user-visible task and before project tools, refresh the safe
  label context with `--label <current-tool>` and `--if-absent` when the installed
  setup helper exists. Preserve both workflow labels and the per-turn fallback.
- For explicit Spill usage-status requests, follow that instruction's installed
  read-only stats-helper command and full aggregate-summary requirements. Use
  the current runtime tool; do not inspect private content to explain usage.

Workflow and Spill artifact preservation:

- When editing, replacing, regenerating, or simplifying workflow, CI/CD,
  release, documentation publishing, hook, setup, install, or agent prompt
  files, preserve existing Spill-specific integration unless the user explicitly
  approves removal.
- Do not delete, disable, or overwrite Spill token-metering hooks, label handoff
  commands, `SPILL_AI_TOOL` / `SPILL_TOKEN_USAGE_AI_TOOL` environment handoff,
  setup helper references, adapter resources, docs publishing artifacts, install
  scripts, or workflow label calls just because a generic workflow template does
  not include them.
- If a workflow entry point, hook file, generated prompt, docs site, release
  script, or publishing path is renamed or replaced, carry the Spill
  responsibility forward in the same change. Update the matching Spill setup
  prompt, runtime instruction, installer, adapter resource, docs artifact, or
  verification path instead of dropping it.
- Removing a Spill workflow, docs, token-metering, installer, adapter, or
  publishing artifact requires explicit user approval, a documented replacement
  path, and verification that the replacement still preserves local metering and
  release/docs behavior.

Runtime hook evidence and privacy:

- A Spill label handoff permission prompt, such as a setup helper `--label
  antigravity ... --if-absent` command, is not a usage hook and is not evidence
  that AGY `PostInvocation` or any lifecycle hook recorded tokens. It only
  writes safe task/stage context for a later exact usage event.
- Do not claim AGY token metering works from mock payload injection, unit tests,
  hook config shape, hook-load logs, hook command execution logs, label file
  writes, or permission prompts alone. Those are setup or adapter checks only.
- AGY usage metering is proved only by a real AGY runtime turn followed by
  concrete local side effects: `antigravity-active-importer-last.json` showing
  imported exact usage, a queued/imported `events-inbox` usage file, or a new
  `token_usage_events` row with `ai_tool = antigravity`.
- Do not force dummy tool calls, permission-list calls, or other hidden
  user-visible tool activity merely to make a runtime hook fire. Such calls are
  diagnostic only and require an explicit user-approved test plan.
- Do not infer `task_type`, `stage`, token counts, token breakdown, or aliases
  from prompts, commands, tool names, file paths, diffs, logs, source content,
  shell history, transcripts, or arbitrary payload values. Use trusted safe
  labels or degrade to `uncategorized/summarize`.
- AGY uses the local active importer. Do not install AGY Stop, PostInvocation,
  or lifecycle hooks for Spill metering; setup removes managed legacy hooks.

Routing and executable evidence:

- Preserve the existing Spill workflow label and metering integration.

Cross-surface settings impact:

- Before adding or changing a `SpillSettings` value, Preferences control, or
  user-visible configuration, record a settings impact map before implementation.
  The map must name the persistence owner and default/migration behavior, every
  reading process, the propagation transport, the refresh/invalidation trigger,
  the expected update latency, and every affected user surface.
- For AI-related settings, always inspect and explicitly mark `affected` or
  `not applicable` with a reason for all of these surfaces:
  1. Preferences.
  2. The main-process compact Spill Panel, which is the general dashboard surface.
  3. The separate `Spill - AI Token Metering` dashboard helper.
  4. The clock-adjacent AI glance in the menu bar status surface.
  5. Web dashboard, Private Usage Upload, sync payloads, or agent-facing summaries
     when the setting changes stored, synced, or remotely presented data.
- For non-AI settings, inspect every compact panel, dashboard, helper-app, and
  menu-bar surface that renders or filters the affected value. A Preferences-only
  implementation is incomplete when another visible surface consumes that state.
- Shared defaults persistence alone is not a real-time synchronization contract.
  When more than one process reads a setting, document and implement the explicit
  notification or IPC path, receiver reload/invalidation behavior, and whether the
  change must appear without restart, reopen, manual refresh, polling, or upload
  sync. Reuse the existing shared-defaults plus distributed-notification bridge
  when it fits; adding a polling loop requires an explicit ARD decision.
- PRD acceptance, ARD data flow, task ownership, tests, and manual verification
  must cover the writer, propagation path, and each affected surface. Verification
  must also prove that `not applicable` surfaces stay unaffected and that no
  duplicate timer, collector, network request, or sync path was introduced.

Claude Code native active importer:

- The primary token metering path for Claude Code is the native Swift importer
  (`TokenUsageClaudeCodeImporter`) that reads `~/.claude/projects/**/*.jsonl`
  directly. The Python Stop hook is a secondary source; both must produce
  identical `span_id` values so dedup works across both.
- Before editing any file under
  `Sources/Spill/TokenMetering/Importers/ClaudeCode/`, read
  `.agents/design/claude-code-importer.md`. It defines the span_id formula,
  turn_index persistence rules, state migration contract, and discovery
  constraints that all agents must follow.
- Key invariants to never violate:
  - `span_id = "span-" + sha256(session_id:model:request_id:turn_index:timestamp:input:output)[:12]`
  - `turn_index` is persistent across cycles via `nextTurnIndexBySource` — never reset to 0 per cycle.
  - State keys use `sha256(sessionID)[:24]`, NOT file paths.
  - Discovery has no date lookback; the coordinator must NOT pass a short `since:` window.
  - Session ID regex is `^[0-9a-f-]{32,}$` (UUID format, not a loose alphanumeric pattern).
  - Legacy state files (missing `next_turn_index_by_source`) must return a fresh empty state.

Before PRD, ARD, task breakdown, or implementation work:

1. Read `.agents/README.md`.
2. Read `.agents/specs/prd.md`, every applicable canonical domain PRD linked
   from that index, and `.agents/specs/ard.md`.
3. Apply the Moru ambiguity gate before PRD, ARD, task breakdown,
   implementation planning, or code work when scope or intent is unclear.
4. For safety-sensitive work, follow `VIBEGUARD.md`.

VibeGuard gate:

- Successful Moru start/review audit results satisfy the corresponding pre/post-edit audits below; do not
  repeat the same audit. Preserve the managed VibeGuard safety rules and use
  audit-only behavior unless a managed-block refresh is explicitly selected.
- Use `--fix` only for low-risk VibeGuard fixes, then inspect the diff.
- Never print secret values. Ask before destructive data actions, production deploys, signing/notarization credential changes, paid-service/model usage increases, or recurring infrastructure.

<!-- vibeguard:start version=1 -->
## VibeGuard

For every task that may change code, configuration, dependencies, data,
deployment, or credentials:

1. Run `vibeguard audit .` before editing.
2. If the audit reports stale VibeGuard guardrails, run `npx --yes @taehwandev/vibeguard@latest update .` once, then rerun `vibeguard audit .`. The default refresh interval is 7 days; do not update more often unless the user asks or the audit reports stale guardrails.
3. If `vibeguard` is unavailable, run `npx --yes @taehwandev/vibeguard@latest audit .` instead and use the same `npx --yes @taehwandev/vibeguard@latest ...` form for fixes.
4. If fixable findings exist, run `vibeguard audit . --fix` before implementing.
5. Never print detected secret values. Keep real secrets only in ignored runtime env files and keep env templates such as `.env.example` and `.env.sample` value-free.
6. Ask before deleting data, running migrations, deploying to production, increasing paid API/model usage, adding recurring infrastructure, or changing credentials. For every real external production deployment, and any deployment whose target is unknown, immediately before execution state the exact target and action and wait for fresh user confirmation. Never infer, reuse, or bypass approval from earlier wording such as "deploy it" or "handle it yourself".
7. Prefer cost-aware architecture. Before adding a paid service, database, queue, background worker, model call, analytics SDK, or cloud resource, explain why existing code or a simpler local/server-side design is insufficient.
8. For web apps, commonize repeated API/model/provider calls behind shared server-side helpers or endpoints. Prefer server-side caching, batching, and rate limits before adding new client-side call paths.
9. Before commit or push, verify `git remote -v`, repository visibility, and changed files. If the repository is public or visibility is unknown, stop before pushing secrets, env files, credentials, deployment, infrastructure, or paid-service changes.
10. After editing, run relevant tests and `vibeguard audit .` again before finishing.
11. Before creating a commit, run `vibeguard audit .`; before pushing or publishing, run `vibeguard audit . --strict`.
12. If execution evidence is available, run `vibeguard evidence .` before the final response and do not claim tests or audits ran unless they were observed.
13. Keep secrets server-side. Do not expose provider keys, database URLs, signing secrets, service-role keys, or webhook secrets to client code.
14. If the user pastes a secret in chat, treat it as exposed. Do not repeat it, put it in commands/logs/files/GitHub secrets/deployment settings/servers, or continue with deployment using that value. Guide the user to rotate it and enter a new value only through a local provider UI or secret-store prompt.
15. Keep VibeGuard scoped to guardrails. Do not clone, vendor, install, or link external playbooks or rule libraries unless the user explicitly asks for that separate setup.
16. Preserve existing repo-local instructions. Only update the managed VibeGuard block between the `vibeguard:start` and `vibeguard:end` markers.

Refresh this managed block only when `vibeguard audit .` reports stale guardrails, or manually with `vibeguard update .` / `npx --yes @taehwandev/vibeguard@latest update .`.
<!-- vibeguard:end -->
