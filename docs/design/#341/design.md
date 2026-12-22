# Design: #341 chore: rebind Claude designer to Opus 5.6 (high) and executor to Sonnet 5.6 (high)

## Context

The lifecycle names four **roles**: `orchestrator`, `designer`, `executor` and `external-reviewer`. Skills never name models (`../shared/architecture.md` :: "Explicit model binding"). Each role's model and reasoning effort are declared in one **channel**, and both values live in the same file. The channels are listed once in the Model binding table of `.claude/skills/_shared/delegation/SKILL.md`, and the shared snapshot describes them in `../shared/data-model.md` :: "Model binding by role" and `../shared/api-spec.md` :: "Role → model and effort binding".

State before this issue (set by #333, commit c0dd635):

| Role | Model channel | Model | Effort channel | Effort |
| --- | --- | --- | --- | --- |
| `orchestrator` | `.claude/settings.json :: model` | `claude-fable-5-2` | `.claude/settings.json :: effortLevel` | `high` |
| `designer` | `.claude/agents/designer.md` frontmatter `model:` | `claude-opus-5-5[1m]` | same file, `effort:` | `high` |
| `executor` | `.claude/agents/executor.md` frontmatter `model:` | `claude-opus-5-5` | same file, `effort:` | `medium` |
| `external-reviewer` | reviewer-owned (`.codex/config.toml` / `.tarnished/review-agy.json`) | reviewer-owned | reviewer-owned | reviewer-owned |

Claude dispatch resolves designer/executor values in this order:

- Model: `roles.<role>.model` in `.tarnished/agent-profile.json` (when non-null), then the frontmatter `model:`, then the session model.
- Effort: `CLAUDE_CODE_EFFORT_LEVEL`, then the frontmatter `effort:`, then the session effort. Effort has no profile level.

Codex-native dispatch does not read the frontmatter. It inherits the active Codex session. `roles.<role>.model` ships as `null`.

How the touched files reach projects:

| File | Mirror check | Downstream |
| --- | --- | --- |
| `.claude/agents/{designer,executor}.md` | `scripts/verify-mirrors.sh` "claude: agents tree" (byte-identical to `templates/claude/.claude/agents/`) | Refresh-managed directory: every project picks up the new pins on its next container start. An `.claude/agents.local/` overlay still wins |
| `.claude/skills/_shared/delegation/SKILL.md` | `verify-mirrors.sh` "claude: skills tree" | Refresh-managed directory |
| `docs/design/shared/*` | none | Not distributed |

## Architecture Overview (delta)

This issue changes values only. The designer's model moves from `claude-opus-5-5[1m]` to `claude-opus-5-6[1m]` and its effort stays `high`. The executor's model moves from `claude-opus-5-5` to `claude-sonnet-5-6` (a bare ID) and its effort rises from `medium` to `high`. The orchestrator and the external reviewer do not change.

No key, channel, precedence rule, module, function or control flow changes. The delegation table and the shared snapshot are rewritten to state the new values, so they keep describing the one channel per role (NFR-2).

## Module Structure (delta)

```
.claude/agents/designer.md                                    # model: claude-opus-5-6[1m] (effort unchanged)
templates/claude/.claude/agents/designer.md                   # mirror, byte-identical
.claude/agents/executor.md                                    # model: claude-sonnet-5-6; effort: high
templates/claude/.claude/agents/executor.md                   # mirror, byte-identical
.claude/skills/_shared/delegation/SKILL.md                    # Model binding table: designer + executor rows
templates/claude/.claude/skills/_shared/delegation/SKILL.md   # mirror, byte-identical
docs/design/shared/data-model.md                              # snapshot (this design commit)
docs/design/shared/api-spec.md                                # snapshot (this design commit)
```

These files must not change (FR-5). `git diff` against `develop` must show none of them:

- `.claude/settings.json` and `templates/claude/.claude/settings.json`
- `.claude/agents/code-reviewer.md` and its template mirror
- `.tarnished/agent-profile.json` and `templates/agent-workflows/.tarnished/agent-profile.json`
- `.codex/config.toml` and `templates/codex/.codex/config.toml`
- `.tarnished/review-agy.json` and `templates/agy/.tarnished/review-agy.json`
- `.devcontainer/scripts/refresh-assets.sh` and `templates/core/.devcontainer/scripts/refresh-assets.sh`

`scripts/`, `tests/`, `.agents/**` and `.tarnished/workflows/**` also stay unchanged.

## Interface Design (delta)

### Public API / Functions

None. No shell function, CLI flag, configuration key or schema changes. The configuration keys (frontmatter `model:` / `effort:`) and their accepted values are already in `../shared/api-spec.md` :: "Role → model and effort binding". No per-issue `api-spec.md` is written for that reason.

### Exact edits

The four agent files must change only on the lines shown (NFR-3). The description, `tools:`, the frontmatter delimiters and the agent body stay the same.

**`.claude/agents/designer.md` and `templates/claude/.claude/agents/designer.md`**. Line 5 changes. Line 6 (`effort: high`) stays.

```diff
 tools: Read, Grep, Glob, Write, Edit, Bash
-model: claude-opus-5-5[1m]
+model: claude-opus-5-6[1m]
 effort: high
 ---
```

**`.claude/agents/executor.md` and `templates/claude/.claude/agents/executor.md`**. Lines 5 and 6 change.

```diff
 tools: Read, Grep, Glob, Write, Edit, Bash
-model: claude-opus-5-5
-effort: medium
+model: claude-sonnet-5-6
+effort: high
 ---
```

**`.claude/skills/_shared/delegation/SKILL.md` and its template mirror, `## Model binding` table, lines 52-53.** Only the Model and Effort cells change. The column layout, the `orchestrator` and `external-reviewer` rows and the prose around the table stay the same.

```diff
-| `designer` | `.claude/agents/designer.md` frontmatter `model:` | `claude-opus-5-5[1m]` | `.claude/agents/designer.md` frontmatter `effort:` | `high` |
-| `executor` | `.claude/agents/executor.md` frontmatter `model:` | `claude-opus-5-5` | `.claude/agents/executor.md` frontmatter `effort:` | `medium` |
+| `designer` | `.claude/agents/designer.md` frontmatter `model:` | `claude-opus-5-6[1m]` | `.claude/agents/designer.md` frontmatter `effort:` | `high` |
+| `executor` | `.claude/agents/executor.md` frontmatter `model:` | `claude-sonnet-5-6` | `.claude/agents/executor.md` frontmatter `effort:` | `high` |
```

Expected `git diff --numstat develop` result: designer `1 1`, executor `2 2`, SKILL.md `2 2`, the same for each template copy.

### Type Definitions (delta)

None.

## Data Flow

Resolution order does not change. Only the shipped defaults at the frontmatter level change:

| Role | Model resolution | Effort resolution | Shipped result (new) |
| --- | --- | --- | --- |
| `designer` | `roles.designer.model` (non-null) → frontmatter → session | `CLAUDE_CODE_EFFORT_LEVEL` → frontmatter → session | `claude-opus-5-6[1m]` / `high` |
| `executor` | `roles.executor.model` (non-null) → frontmatter → session | `CLAUDE_CODE_EFFORT_LEVEL` → frontmatter → session | `claude-sonnet-5-6` / `high` |

These are unchanged:

- `orchestrator`: `claude-fable-5-2` / `high` from `.claude/settings.json`.
- `code-reviewer`: no pins. It inherits the session values.
- Codex-native designer and executor: they inherit the Codex session (`gpt-6.3-astra` / `high`).
- `external-reviewer`: its reviewer-owned files.

A downstream project with `roles.executor.model` set keeps its own model and now runs it at the frontmatter's `effort: high`. Effort has no profile level, so a profile override cannot pin effort. This behaviour already existed and is stated in the delegation skill and the snapshot.

**Propagation.** After merge, existing projects get both agent files and the delegation skill on their next container start (refresh-managed directories). New projects get them at scaffold. No setting, manifest or helper migration is needed.

## Error Handling

This repository's code gains no error paths. Failures can come only from the Claude Code runtime handling the new values:

| Condition | Behavior | Handling |
| --- | --- | --- |
| The runtime or account does not serve `claude-opus-5-6` (for example under zero data retention without authorization), or does not accept the `[1m]` suffix | Designer dispatch fails, or runs on a different model than pinned | A downstream project sets `roles.designer.model` in its `.tarnished/agent-profile.json`. Only the dispatcher runtime can show whether `[1m]` is accepted, the same caveat already recorded for the Opus 5.5 pin (`../shared/data-model.md`) |
| The runtime does not serve `claude-sonnet-5-6` | Executor dispatch fails | `roles.executor.model` override, as above |
| `CLAUDE_CODE_EFFORT_LEVEL` is set | It overrides `effort: high` on both agents | Intended operator override. Unchanged |
| A container restart on this branch before merge | Refresh copies `develop`'s `.claude/agents/**` and `.claude/skills/**` over the branch edits and writes backups under `.tarnished/backups/` | Existing behaviour. Restore with `git checkout -- <path>` (see workflow) |

Cross-link: `../shared/api-spec.md` :: "Error Responses" is unchanged.

## Implementation Notes

- **The `[1m]` suffix stays only on the designer.** This is an accepted user decision. The designer reads the whole shared snapshot (about 3.4k lines across five files) plus the per-issue inputs in one fresh context. The executor's bare ID follows today's executor pin.
- **The executor moves from Opus tier to Sonnet tier at higher effort.** The values come from the issue. The issue's Risk Factors already note the effect: every later lifecycle run has different implementation cost and behaviour. The design adds no compensating change.
- **No prose elsewhere becomes false.** A search of `.claude/**`, `.agents/**`, `.tarnished/**`, `templates/**`, `docs/*.md`, `AGENTS.md`, `CLAUDE.md` and `README.md` for `opus`, `sonnet`, `[1m]` and executor-effort wording found:
  - The pins themselves (four agent files).
  - The delegation table (two copies).
  - Generic effort vocabulary (the accepted-value lists in the delegation skill and in `review-agy.sh` / `review-agy.json` / `docs/setup.md`).
  - `execution-codex.md` / `execution-agy.md`, which say Codex/agy subagents inherit their session and stay true.

  No file calls the executor Opus-tier or medium-effort in prose. Two delegation paragraphs talk about pins without naming values and stay true: the orchestrator paragraph, and "Values are pinned model IDs rather than aliases …". The issue's last task ("documentation that states the old pins, if any remains") therefore covers only the six files above plus the snapshot.
- **No new test.** No bats file reads agent frontmatter, the delegation table or a Claude model ID:
  - `tests/reviewer_config.bats` guards only `gpt-[0-9]` and `gemini-…` IDs and the agy config.
  - `tests/common_json.bats` reads `settings.json` merge fixtures (`claude-fable-5`, a fixture value, not a pin).
  - `tests/refresh_assets.bats` and `tests/setup_maintenance.bats` use `roles.executor.model` fixture values (`custom`, `developer-model`).
  - `tests/setup_upgrade.bats` has no pin reference.

  The mirror pairs are covered by `verify-mirrors.sh`. A "the old Claude ID appears nowhere" guard like the reviewer ones would have to spell the old ID and be rewritten on every re-pin. A Claude-ID allow-list would have to enumerate `settings.json`, test fixtures and the delegation skill. Neither is required by an FR, and #333 also avoided tests that name shipped pin values. NFR-4 is met by running the existing suite.
- **FR-4 grep result.** After the design commit, `git grep -n -E 'claude-opus-5-5|claude-sonnet-5-5' -- .claude .tarnished .codex templates docs/design/shared` returns exactly one line: the #333 row of `docs/design/shared/data-model.md` :: "Schemas / Migrations", which describes that issue's change. The new #341 row says "Opus 5.5" in words rather than repeating the old ID, so the history adds no second hit. `.tarnished/backups/` is gitignored, which is why the check uses `git grep` over tracked files, as in #333.
- **NFR-2 check.** The new IDs `claude-opus-5-6` / `claude-sonnet-5-6` must appear outside `docs/` only in the four agent files and the two delegation copies.
