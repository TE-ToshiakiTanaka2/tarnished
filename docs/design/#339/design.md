# Design: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

## Context

Tarnished generates devcontainer projects for AI coding agents. `scripts/lib/agents.sh :: AGENT_DEFINITIONS` defines each agent once: `claude` (always installed), and `codex` and `agy` (optional). The definition gives each agent's refresh destinations. `refresh-assets.sh` embeds a byte-identical copy of that block (`tests/agent_definition.bats`). It refreshes an agent's destinations only while that agent is enabled. For `agy`, enabled means that the profile or manifest identifier keys name it; a file at an `agy` destination is not evidence. The destination rows are appended in updater code (`templates/<id>/<dst> → <dst>`) and are not rows of the default `refresh.json`.

`/review` resolves the reviewer from a table with one row per reviewer (`.claude/skills/review/SKILL.md` Phase 2). It records each reviewer's model and reasoning effort in the artifact label:

- **Codex** reads both from `ISSUE_WORKTREE/.codex/config.toml` (`model`, `model_reasoning_effort`). That file is also the Codex session default. It is refresh-managed: an edited copy is backed up, then replaced. It is tracked by `!.codex/config.toml`. Current value: `gpt-6-astra` / `high`.
- **Antigravity CLI** is run by `.claude/scripts/review-agy.sh`, which runs from the session's project root, never from the reviewed branch. #336 decided that the runner passes neither `--model` nor `--effort` and records `<saved label> (configured)` or `default` with effort `inherited`, and that no Gemini model ID appears in a distributed file (#336 NFR-1, §D5 "Model and effort", restated in `AGENTS.md` §4).

The runner's other properties are not touched by this issue:

- session-only deny rules in `--settings`;
- exactly one `init` event in `request-review` mode;
- exactly one `SUCCESS` result with a complete verdict line;
- change detection by git fingerprint plus a ctime scan of the worktree and its git directories;
- exit codes 0/2/3/4/5.

The user reversed the #336 decision **for review runs only**. The `agy` review model and effort become a repository setting with a shipped default (Gemini Neon, high), declared once and changeable downstream. The Codex model moves to `gpt-6.3-astra`, still `high`, through the shared key. External facts and their evidence levels are in [research.md](research.md).

### Requirement trace

| Requirement | Design section | Tests (workflow.md) |
| --- | --- | --- |
| FR-1 Codex model bump | §D1 | `reviewer_config.bats` (Step 1), runtime check (Step 10) |
| FR-2 `agy` review configuration, single source | §D2 | `reviewer_config.bats` guard, `verify-mirrors.sh` (Steps 1, 2) |
| FR-3 Runner applies the configuration | §D4 | `review_agy.bats` (Step 6), runtime check (Step 10) |
| FR-4 Attribution | §D4 "Meta file", §D5 | `review_agy.bats` (Step 6) |
| FR-5 Review runs only | §D4 "What does not change" | `review_agy.bats` forbidden-flag and `~/.gemini` tests (Step 6) |
| FR-6 Which copy is read | §D4 "Resolution" | `review_agy.bats` worktree-vs-cwd and linked-worktree tests (Step 6) |
| FR-7 Distribution | §D3 | `plugin_agy.bats`, `refresh_assets.bats`, `setup_upgrade.bats`, `agent_definition.bats`, `verify-mirrors.sh` (Steps 2–5) |
| FR-8 Updater migration | §D3 "Updater migration" | `refresh_assets.bats`, `setup_upgrade.bats` (Step 5) |
| FR-9 Contracts and documentation | §D6 | `verify-mirrors.sh`, grep guards (Steps 7–9) |
| NFR-1 One declaration site per reviewer | §D1, §D2, §D5 | `reviewer_config.bats` guards (Step 1) |
| NFR-2 Security | §D4 "Validation" | `review_agy.bats` invalid-value table (Step 6) |
| NFR-3 Backward compatibility | §D3 "Existing projects", §D4 "Absent configuration" | `review_agy.bats` absent case, `plugin_agy.bats` gitignore test, `refresh_assets.bats` no-agy cases |
| NFR-4 Shell rules | all script changes | shellcheck + review (Step 9) |

## Architecture Overview (delta)

```
.codex/config.toml, templates/codex/.codex/config.toml   ~ model = "gpt-6.3-astra" (effort stays "high"); header
templates/agy/.tarnished/review-agy.json                NEW  agy external-review model + effort (single source)
.tarnished/review-agy.json                              NEW  workspace mirror
scripts/lib/agents.sh                                   ~ agy destinations: .agents/mcp_config.json,.tarnished/review-agy.json
templates/core/.devcontainer/scripts/refresh-assets.sh  ~ definition block (byte-identical) — nothing else
  + workspace copy
scripts/lib/refresh-legacy.json                         + #336 updater hash (2942806)
tests/fixtures/refresh-assets.pre-339.sh                NEW  bytes of the #336 updater
scripts/lib/common.sh                                   + MANIFEST_EXCLUDE_GLOBS .tarnished/review-agy.json
templates/agy/plugin.sh                                 ~ plugin_copy installs .tarnished/review-agy.json
scripts/verify-mirrors.sh                               + pair agy: .tarnished/review-agy.json
templates/claude/.claude/scripts/review-agy.sh          ~ reads/validates <worktree>/.tarnished/review-agy.json,
  + workspace mirror                                      passes --model/--effort, checks init.model, meta fields
skills / projections / docs / AGENTS.md                 ~ the old rule replaced (§D6)
```

The Codex half changes one value in a mirrored pair. The `agy` half adds one agent-owned file and one runner feature. The file lives under `.tarnished/`, which is tracked in every project, so no `.gitignore` change is needed. It is distributed exactly like `.agents/mcp_config.json`: an agent destination with a row derived in code, gated on `agy` being enabled. Because it is a destination, both definition-block copies change, and with them the updater bytes. That triggers the FR-8 migration.

## Module Structure (delta)

| Path | Status | Purpose |
| --- | --- | --- |
| `.codex/config.toml`, `templates/codex/.codex/config.toml` | modified | `model = "gpt-6.3-astra"`; header comment (§D1); byte-identical |
| `templates/agy/.tarnished/review-agy.json` | new | the `agy` review configuration (§D2) |
| `.tarnished/review-agy.json` | new | workspace mirror |
| `scripts/lib/agents.sh` | modified | `agy` row gains the destination `.tarnished/review-agy.json` |
| `templates/core/.devcontainer/scripts/refresh-assets.sh`, `.devcontainer/scripts/refresh-assets.sh` | modified | the definition block only, byte-identical to `agents.sh` |
| `scripts/lib/refresh-legacy.json` | modified | append `{commit: 29428068a75e32be6738376d9ba369086b79f42d, sha256: sha256:2b1d7f101fb740485bc0619f810c8931c170925241f629a30dbca149a7b73fc6}` |
| `tests/fixtures/refresh-assets.pre-339.sh` | new | `git show 2942806:templates/core/.devcontainer/scripts/refresh-assets.sh` |
| `scripts/lib/common.sh` | modified | `MANIFEST_EXCLUDE_GLOBS` gains `.tarnished/review-agy.json`, in the agent-destination group |
| `templates/agy/plugin.sh` | modified | `plugin_copy` copies the file; header comment lists it |
| `scripts/verify-mirrors.sh` | modified | new pair |
| `templates/claude/.claude/scripts/review-agy.sh`, `.claude/scripts/review-agy.sh` | modified | §D4 |
| `templates/claude/.claude/skills/review/SKILL.md` + mirror | modified | `agy` row, Phase 2, Phase 3D, Phase 4 label, Error Handling (§D5) |
| `templates/claude/.claude/skills/_shared/delegation/SKILL.md` + mirror | modified | `external-reviewer` binding row and single-source sentence |
| `templates/codex/.agents/skills/review/SKILL.md` + mirror | modified | single-source sentence |
| `templates/codex/.agents/skills/flow/references/execution-agy.md` + mirror | modified | "Session defaults and roles" |
| `templates/agent-workflows/.tarnished/workflows/review.md` + mirror | modified | single-source sentence |
| `templates/codex/AGENTS.md` | modified | Foundation Maintenance lists the new applicable file |
| `AGENTS.md` (workspace, not a mirror) | modified | §3, §4, §6, §7 |
| `docs/setup.md`, `docs/maintenance.md` | modified | §D6 |
| `tests/reviewer_config.bats` | new | Codex pin, ID guards (§D7) |
| `tests/review_agy.bats`, `tests/agent_definition.bats`, `tests/plugin_agy.bats`, `tests/refresh_assets.bats`, `tests/setup_upgrade.bats` | modified | §D7 |

## Interface Design (delta)

### Public API / Functions

| Name | Signature | Description |
| --- | --- | --- |
| `review-agy.sh` | `--probe` \| `--worktree <dir> --prompt-file <file> [--meta-file <file>] [--timeout <s>]` | **CLI unchanged.** The configuration path is derived from `--worktree` (§D4). `--probe` never reads it |
| `resolve_review_config` (runner, new) | `(worktree) -> sets REVIEW_MODEL, REVIEW_EFFORT, CONFIG_STATE; returns 1 with CONFIG_REASON on invalid` | Reads and validates `<worktree>/.tarnished/review-agy.json` (§D4) |
| `resolve_model_label` (runner) | unchanged | Used only when no model is configured |
| `write_meta` (runner) | `(status, conversation_id, worktree_unchanged)` | Emits the extended meta schema (§D4) |
| `agent_field agy destinations` | → `.agents/mcp_config.json,.tarnished/review-agy.json` | New value; every consumer already splits on `,` |

Full contract: [api-spec.md](api-spec.md).

### Type Definitions (delta)

**`AgyReviewConfig`**: `<project>/.tarnished/review-agy.json`, strict JSON, one object:

| Key | Type | Required | Rule |
| --- | --- | --- | --- |
| `$comment` | string | no | Ignored; human guidance (JSON has no comments) |
| `model` | string \| null | no | `null` or absent: unset. Otherwise must match `^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$` |
| `effort` | string \| null | no | `null` or absent: unset. Otherwise one of `none`, `low`, `medium`, `high`, `xhigh`, `max` (`agy --help`) |

Any other key, a non-object, more than one JSON value, a file over 4096 bytes, or a `model` / `effort` disagreement (§D4) makes the file invalid.

Shipped content (template and workspace mirror, byte-identical):

```json
{
  "$comment": "Antigravity CLI external-review model and reasoning effort. Read by .claude/scripts/review-agy.sh from the reviewed worktree and passed as agy --model/--effort for review runs only. model: an id listed by `agy models`; effort: none, low, medium, high, xhigh or max. Set a value to null to use agy's own setting. See docs/setup.md (Antigravity CLI).",
  "model": "gemini-4-neon-high",
  "effort": "high"
}
```

**`AgyReviewMeta`** (extended): `{reviewer, auth, model, effort, config, model_confirmed, status, conversation_id, worktree_unchanged}`. The new fields are `config` and `model_confirmed`, and `status` gains two values. See §D4.

## Data Flow

### 1. Codex review (unchanged flow, new value)

`/review` reads `ISSUE_WORKTREE/.codex/config.toml`, passes `-c model="gpt-6.3-astra" -c model_reasoning_effort="high"` and labels the artifact `Codex CLI (model: gpt-6.3-astra, reasoning effort: high)`. Codex-primary sessions use the same pair.

### 2. Scaffold (`--agy`, or `agy` named as primary or reviewer)

`templates/agy/plugin.sh :: plugin_copy` runs `mkdir -p "${target_dir}/.tarnished"`, then `copy_with_confirm "${PLUGIN_DIR}/.tarnished/review-agy.json" "${target_dir}/.tarnished/review-agy.json"`, next to the existing `mcp_config.json` copy. `.tarnished/` is tracked by the generated `.gitignore`, so the first commit includes the file. The manifest does not record it (`MANIFEST_EXCLUDE_GLOBS`).

### 3. Refresh (container start, `--refresh`, root `--upgrade`)

With `use_default_managed_paths: true`, `agent_destination_rows` now yields `templates/agy/.tarnished/review-agy.json → .tarnished/review-agy.json` in addition to the `mcp_config.json` row. `row_gated_off` skips it unless `agy` is enabled (identifier keys only). Within an `agy` project the refresh contract applies unchanged: a missing file is installed; a differing file is backed up under `.tarnished/backups/<run>/.tarnished/review-agy.json`, then replaced. Explicit custom or empty catalogs receive no derived rows, as before.

### 4. `agy` review run

See §D4 and [flowchart.md](flowchart.md). In short:

1. Probe.
2. Resolve the configuration from the worktree. Invalid → exit 4 before `agy` runs.
3. Build the settings, take fingerprint F1, create the marker.
4. Run `agy … [--model M] [--effort E]`.
5. Change check.
6. Success predicate, now including `init.model == M` when M was requested.
7. Write the meta file.

The shared `/review` sequence in `../shared/sequence.md` is updated in place.

## Error Handling

| Condition | Behaviour | Exit | `status` / `config` |
| --- | --- | --- | --- |
| No `.tarnished/review-agy.json` in the worktree | As before #339: no `--model` / `--effort`; model label `<saved label> (configured)` or `default`; effort `inherited` | as before | `config: "absent"` |
| File present but not readable (permissions) | As absent, with a stderr warning naming the path (FR-3 "unreadable") | as before | `config: "unreadable"` |
| File invalid: symlink, `.tarnished` a symlink, not a regular file, over 4096 bytes, not exactly one JSON object, unknown key, non-string `$comment`, model not a plain token, effort outside the enum, model / effort disagreement | Failed run. `agy` is never started. The message names the file and the rule, never echoes the raw value | 4 | `CONFIG_INVALID` / `invalid` |
| `agy` rejects the requested model or effort (exit ≠ 0, `result` ERROR, no `init`) | Failed run through the existing "exactly one `init` event" check. The reason adds `(requested --model <M> --effort <E> from .tarnished/review-agy.json; check agy models)`, and the `error` field and stderr tail are printed as today | 4 | `ERROR` (agy's status when present) / `valid` |
| `init.model` missing or different from the requested model | Failed run: `init model is '<x>', not the requested '<M>'` | 4 | `MODEL_MISMATCH` / `valid` |
| Probe fails | Unchanged; the configuration is not read | 3 | `UNAVAILABLE` |
| Worktree changed | Unchanged | 5 | `WORKTREE_CHANGED` |

No path falls back to another model (FR-3). `/review` handles exit 4 with the existing shared failed-run rule. Its existing entry "Configured model or effort rejected by the reviewer CLI: report the rejection rather than silently falling back" now applies to `agy` too.

## Implementation Notes

### D1: Codex bump (FR-1, NFR-1)

- Both `config.toml` copies: `model = "gpt-6.3-astra"`, `model_reasoning_effort = "high"` unchanged, byte-identical (`verify-mirrors.sh` pair `codex: config.toml`).
- New header comment (FR-9), in both copies:

  ```toml
  # Session and review model, pinned rather than always-latest: /review records the
  # resolved model and reasoning effort in the review artifact, so the pair
  # below is what reviews are attributed to. This file is their only declaration
  # site. Validate any change with `codex exec --strict-config` plus a minimal
  # runtime check (a one-line prompt with the new values) before committing it.
  ```

- No skill, script or profile names the Codex model. The `/review` Codex row already reads the file. `reviewer_config.bats` (§D7) asserts both the value and the absence of `gpt-6-astra` from every tracked file outside `docs/design/`, `docs/review/` and `tests/`.
- Refresh: `.codex/config.toml` is already a catalog row. Existing Codex projects receive the new value on their next container start: differing bytes are backed up, then replaced. That is the established #308/#333 behaviour, and no updater change is needed for it.

### D2: The `agy` review configuration (FR-2, NFR-1)

**Path: `.tarnished/review-agy.json`.** It is agent-owned, its source is `templates/agy/.tarnished/review-agy.json`, and `templates/<flavor>/.tarnished/` is an allowed flavor subdirectory (`AGENTS.md` §4). Why this path:

- **It is tracked everywhere without a `.gitignore` change.** FR-6 reads the file from the issue worktree, and a worktree holds only tracked files. Under `.agents/` the file would be hidden by `.agents/*`. It would need a new re-include block, and refresh never edits an existing project's `.gitignore`. Existing `agy` projects would then receive the file but never commit it, and every review would silently use `agy`'s defaults. `.tarnished/` has no ignore rule except `refresh-state.json` and `backups/`, so NFR-3 ("no marker string changes") holds trivially.
- **It does not overlap any catalog row** (`.tarnished/workflows/*`, `.tarnished/workflows/erd`). It is not one of the developer-owned names that `reconcile_file` preserves (`refresh.json`, `refresh-state.json`, `agent-profile.json`, `backups/`), and `valid_catalog` accepts it.
- **It is vendor-neutral Tarnished configuration**, not an `agy`-native file. `agy` has no repository-level settings file (#336 research), and `.agents/mcp_config.json` follows `agy`'s own schema, which unknown keys could break.

Rejected alternatives:

- `.agents/<name>`: ignored in existing projects; see above.
- New keys in `.agents/mcp_config.json`: a vendor schema, and it mixes concerns.
- `roles.external-reviewer.model` in `agent-profile.json`: forbidden by NFR-1, and the profile is not refresh-managed, which contradicts FR-7.
- Under `.claude/scripts/`: inside an ungated catalog row, and the runner's copy is the session root's, not the worktree's, which contradicts FR-6.
- A file at the project root: outside the flavor shape.

**Format: JSON, read with `jq`.** `jq` is already a hard dependency of the runner (exit 3 without it). TOML would match `.codex/config.toml`, but it would need a TOML parser the runner does not have, or a hand-rolled `grep`/`sed` parser. Such a parser is the kind of input handling NFR-2 warns against. `$comment` carries the guidance a TOML comment would.

**Form: the catalog id plus a separate `effort` key** (`"gemini-4-neon-high"` + `"high"`). Both values are passed (FR-3). The reasons, from [research.md](research.md):

1. `agy models` lists only effort-specific ids (A1, A2). `gemini-4-neon-high` is the id a developer finds there and copies; the base `gemini-4-neon` is not listed.
2. `init.model` echoes the requested id (A4). With the catalog id, the runtime check therefore confirms the exact catalog entry "Gemini Neon (High)", which makes the effort part of what is confirmed. With the base id plus `--effort` (A6), only `gemini-4-neon` is confirmed. The effort could not be confirmed at all, because `init` has no effort field (A8).
3. Passing `--effort` as well was verified with the catalog id (A5). It satisfies FR-2/FR-3, which ask for two declared values, each passable and each recordable as unset (`default` / `inherited`).

**Consistency rule.** If `effort` is set and the model's last `-` segment is one of the effort values but differs from `effort`, the file is invalid (exit 4). For example, `gemini-4-neon-low` with `high` is invalid. The rule only fails runs, and it prevents an artifact that says "reasoning effort: high" for a model whose catalog entry says Low. Ids without an effort-shaped suffix (`gemini-pro-orchestrator`) are not checked; their effort is recorded as requested.

**FR-4 recording for the chosen form.** The shipped file produces the meta `model: "gemini-4-neon-high"`, `effort: "high"`, `model_confirmed: true` and the label `Antigravity CLI (model: gemini-4-neon-high, reasoning effort: high)`. The model is confirmed by `init.model`. The effort is requested, accepted by `agy` (an unacceptable selection fails before `init`, A7), and confirmed through the model id by the consistency rule. The design claims no more than that (A11).

### D3: Distribution, refresh and migration (FR-7, FR-8, NFR-3)

- **Agent definition.** In both `agents.sh` and the two `refresh-assets.sh` copies (one edit, three byte-identical blocks):

  ```
  "agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json,.tarnished/review-agy.json"
  ```

  `agent_enabled`, `row_gated_off`, `agent_destination_rows` and `shared_assets_enabled` already iterate comma-separated destinations, so no code changes. `agy` is still enabled by identifier keys alone. A developer's own `.tarnished/review-agy.json` in a project that never selected `agy` is never reconciled, backed up or recorded, exactly as for `mcp_config.json` (#336 §D7 "Agent evidence").
- **Not a default `refresh.json` row.** The #336 reasoning applies unchanged. Every deployed updater reads the upstream catalog, and the #336 updater and older ones would install a catalog row into every project, including those without `agy`. The default `refresh.json` and its workspace mirror stay unchanged.
- **Scaffold**: Data Flow §2. **Manifest**: `MANIFEST_EXCLUDE_GLOBS` gains the exact path. The existing test "agent destinations are excluded from manifest tracking" then covers it.
- **Gitignore**: no change. The Antigravity block (`# Antigravity CLI (track workspace MCP config)`) and every other marker stay byte-identical.
- **Workspace (FR-7 dogfooding).** `.tarnished/review-agy.json` mirrors the template and is checked by a new `verify-mirrors.sh` pair:

  ```bash
  check_pair "agy: .tarnished/review-agy.json" \
      ".tarnished/review-agy.json" "templates/agy/.tarnished/review-agy.json"
  ```

  The workspace profile is the unrendered mirror, so the workspace updater does not enable `agy` and does not refresh this file. The mirror check keeps it current, as it does for `mcp_config.json`. Reviews of this repository read the copy in the issue worktree.
- **Updater migration (FR-8).** The definition block changes, so the updater bytes change.
  - Append the #336 updater to `helper_hashes`: commit `29428068a75e32be6738376d9ba369086b79f42d`, `sha256:2b1d7f101fb740485bc0619f810c8931c170925241f629a30dbca149a7b73fc6`. Template and workspace copies are identical at that commit.
  - Save its bytes as `tests/fixtures/refresh-assets.pre-339.sh`.
  - Both updater copies change in the same commit and stay byte-identical.
- **Existing `agy` projects.** These steps happen in order:
  1. *Next container start.* The installed #336 updater refreshes `.claude/scripts/review-agy.sh` through the ungated `.claude/scripts` row, so the new runner arrives. That updater has no row for `.tarnished/review-agy.json`, so the configuration does not arrive. The runner finds it absent and behaves as before #339. This is the case FR-3's "absent" clause exists for.
  2. *`setup.sh --refresh` or root `--upgrade`.* The #336 updater is recognized by its hash and replaced. The current updater then installs `.tarnished/review-agy.json` in the same run. Any developer file already there is backed up first.
  3. *Commit.* The file must be committed before issue worktrees see it (FR-6). Until then, reviews of branches without it run with `agy`'s defaults and are labelled accordingly.
- **Projects without `agy`.** No updater, old or new, installs the file: the row is gated, or absent in older updaters, and it is not a catalog row. Only the refreshed runner changes, and without a configuration it behaves as before.
- **Downstream edits.** The ownership is that of `.codex/config.toml` (FR-7), and the docs say so:
  - *Per branch.* Edit `.tarnished/review-agy.json` on a branch and commit it. The reviewer reads the issue worktree's copy, so that branch's review uses and records the new value. This is the FR-6 path, and refresh never touches worktree checkouts outside the project root.
  - *Project root.* Container-start refresh replaces an edited copy with the distributed one, after a verified backup, exactly as for `.codex/config.toml`.
  - *Lasting project value.* Use a custom catalog (`use_default_managed_paths: false`). Either keep an explicit mapping with a whole-file `.local` overlay, or omit the mapping so the file is no longer refreshed (docs/maintenance.md "Customization"). This is the same story as for Codex settings. The design does not add a new override channel.

### D4: Runner (FR-3, FR-4, FR-5, FR-6, NFR-2)

**Resolution (FR-6).** After the probe succeeds and before the settings are built, `resolve_review_config "$worktree"` reads `${worktree}/.tarnished/review-agy.json`. `$worktree` is the already-resolved `--show-toplevel` of `--worktree`, so a linked worktree uses its own checkout. The runner itself still comes from the session's project root (`/review` Phase 3D), so a branch can change the review model only through this validated data, never the runner's logic. The probe stays first, so exit 3 keeps meaning "unavailable" whatever the worktree holds. There is no new CLI option: a `--config` option would be a second channel.

**Validation (NFR-2)**, in order, first failure wins (each → `CONFIG_INVALID`, exit 4):

1. Neither the path nor its parent `.tarnished` exists → `absent` (defaults). `[[ -e || -L ]]` is used, so a dangling symlink counts as present.
2. `${worktree}/.tarnished` is a symlink, or the file is a symlink → invalid. A tracked symlink must not make the runner read outside the worktree.
3. Not a regular file → invalid.
4. Not readable → `unreadable` (defaults, plus a warning). FR-3 makes this a default, not a failure.
5. Size over 4096 bytes (`wc -c`) → invalid.
6. One `jq -s` pass over the file:
   - exactly one value, and it is an object;
   - no key outside `$comment`, `model`, `effort` (the message counts the unknown keys and does not print them);
   - `$comment`, when present, is a string;
   - `model` is null or absent, or a string matching `\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z`;
   - `effort` is null or absent, or one of the enum values.

   `\A` / `\z` are mandatory: in jq's Oniguruma regex `$` also matches before a final newline, which was checked with jq 1.7, where `"abc\n" | test("^[a-z]+$")` is `true`. A value with a trailing newline would otherwise pass and reach argv. jq outputs the two values only after all checks pass.
7. The values are checked again in bash, `[[ "$m" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$ ]]` and enum membership. This is defense in depth.
8. The consistency rule (§D2).

The values are never `eval`ed or word-split. They become separate argv elements of an array, and the leading alphanumeric character rules out option injection:

```bash
local -a model_args=()
[[ -z "$REVIEW_MODEL" ]] || model_args+=(--model "$REVIEW_MODEL")
[[ -z "$REVIEW_EFFORT" ]] || model_args+=(--effort "$REVIEW_EFFORT")
timeout --kill-after=30 "$timeout_s" "$agy_bin" \
    --input-format stream-json --output-format stream-json \
    --disable-slash-commands --settings "$settings_json" "${model_args[@]}" < … > … 2> …
```

(Bash ≥ 4.4 expands an empty array under `set -u`; the devcontainer's bash is 5.x.)

**Labels.**

- `MODEL_LABEL` = `REVIEW_MODEL` when set, else `resolve_model_label` (the unchanged #336 behaviour).
- `EFFORT_LABEL` = `REVIEW_EFFORT` when set, else `inherited`.

**Predicate.** Insert after the `permission_mode` check, only when `REVIEW_MODEL` is set: `jq -r '.init.model // "" | strings'` must equal `REVIEW_MODEL` exactly. Otherwise `fail_run "init model is '<x>', not the requested '<M>'" MODEL_MISMATCH`. When the `init` count is 0 and a model or effort was requested, the existing reason gets the hint from the Error Handling table. No vendor text is parsed. `model_confirmed` is set to true only on the success path with `REVIEW_MODEL` set.

**Meta file.** The schema is extended additively:

```json
{"reviewer":"agy","auth":"account","model":"gemini-4-neon-high","effort":"high",
 "config":"valid","model_confirmed":true,"status":"SUCCESS",
 "conversation_id":"…","worktree_unchanged":true}
```

- `model`: the requested id, else `<label> (configured)`, else `default`.
- `effort`: the requested value, else `inherited`.
- `config`: `absent` \| `unreadable` \| `valid` \| `invalid`; empty for probe-stage `UNAVAILABLE`.
- `model_confirmed`: boolean.
- `status` gains `CONFIG_INVALID` and `MODEL_MISMATCH`.

The write itself is unchanged: temporary file, then `mv -T`.

**Absent configuration (acceptance "behaves exactly as before").** The `agy` argv, stdin, session settings, change detection, exit codes, stdout, and the `model` / `effort` values are byte-for-byte as before #339. The meta file gains `config: "absent"` and `model_confirmed: false`. Adding them is a reported decision (below).

**What does not change (FR-5).**

- Never `-p`, `--mode` or `--dangerously-skip-permissions`.
- Nothing is written under `~/.gemini`. `--model` and `--effort` are session flags (A3, A9), and the settings stay session-only.
- The deny rules, the `init` count and `request-review` check, the result and verdict checks, the fingerprint, the ctime scan, and exit codes 3/4/5 are unchanged.
- The configuration is read before F1 and the marker. Reading changes only the atime, which neither check uses, so the change-detection guarantees and their documented limits are unchanged (NFR-2).
- Interactive `agy` sessions never read the file. They keep `/model` and `/effort`.

**Header comment.** The paragraph "The runner passes no --model and no --effort …" becomes:

```
# Model and effort come only from .tarnished/review-agy.json in the reviewed
# worktree (validated: model a plain id, effort none|low|medium|high|xhigh|max;
# never eval'd). Without the file, or for an unset value, nothing is passed for
# that value and agy's own setting applies (model recorded as "<label>
# (configured)" or "default", effort as "inherited"). An invalid or rejected
# value, or an init.model that differs from the requested model, is a failed
# run (exit 4); the runner never falls back to another model. It writes nothing
# under ~/.gemini and nothing inside the worktree or its git directories.
```

The exit-4 list in the header gains "an invalid review configuration, init.model differing from the requested model".

### D5: `/review`, delegation and projections (FR-4, FR-9, NFR-1)

The skills name **the file**, never a model id.

- **Reviewer table, `agy` row.**
  - *Model / effort source:* `ISSUE_WORKTREE/.tarnished/review-agy.json :: model`, `:: effort`, read and validated by the runner and reported in its meta file. An absent file or unset value falls back to `~/.gemini/antigravity-cli/settings.json :: model` as `<label> (configured)`, else `default`, with effort `inherited`.
  - *Artifact label:* `Antigravity CLI (model: <meta model>, reasoning effort: <meta effort>)`.
- **Phase 2 paragraph.** Add: "For Antigravity CLI, do not read the file yourself. The runner reads it from the `--worktree` it is given, validates it, passes the values to `agy`, and reports what it requested and confirmed in the meta file." The `roles.external-reviewer` sentence becomes "the selected reviewer's configuration file named in its table row is the single declaration site".
- **Phase 3D step 3.** "passes no `--model` or `--effort`" becomes: "passes `--model` / `--effort` only from `ISSUE_WORKTREE/.tarnished/review-agy.json` (validated; neither when absent or unset), and also requires `init.model` to equal a requested model". **Step 4**: take the label's model and effort from the meta file's `model` and `effort`.
- **Phase 4 label example**: `Antigravity CLI (model: <meta model>, reasoning effort: <meta effort>)`.
- **Error Handling.** One `agy` sub-bullet: `CONFIG_INVALID` / `MODEL_MISMATCH` / a rejected model are failed runs, and the message names `.tarnished/review-agy.json`. To fix, correct the file on the branch or set the value to `null`.
- **`_shared/delegation/SKILL.md`.**
  - Binding table `external-reviewer` row: "(Codex: `.codex/config.toml :: model`; Antigravity CLI: `.tarnished/review-agy.json :: model`)" and the effort equivalents.
  - Line "its model and reasoning effort come from the reviewer CLI's own config, which is their single source" becomes "… come from the reviewer's configuration file named in its `/review` table row (Codex: `.codex/config.toml`; Antigravity CLI: `.tarnished/review-agy.json`), which is their single declaration site".
- **`.tarnished/workflows/review.md` step 4.2 and `.agents/skills/review/SKILL.md` step 4**: the same replacement of the "reviewer CLI's own config" sentence, without per-vendor paths (they point at the table).
- **`execution-agy.md` "Session defaults and roles"**: "The interactive session model and reasoning effort are your own `agy` settings (`/model`, `/effort`); Tarnished does not change them. The external-review model and effort are the one repository-level `agy` setting: `.tarnished/review-agy.json`, which `.claude/scripts/review-agy.sh` passes to review runs only. Never pass a Claude or Codex model ID to `agy`. …"
- `agent-profile.json` is unchanged: `roles.external-reviewer` still has no `model` (NFR-1).

### D6: Contracts and documentation (FR-9)

Every current statement of the old rule, and every mirror:

| File (mirror) | Change |
| --- | --- |
| `AGENTS.md` §4 (`templates/agy/` bullet) | Two agent-owned destinations. The runner "must never pass `-p`, `--mode` or `--dangerously-skip-permissions`; it passes `--model` / `--effort` only with values read from the reviewed worktree's `.tarnished/review-agy.json`, validated as plain tokens, and fails (exit 4) on an invalid or rejected value or an `init.model` mismatch, never falling back to another model". "No Gemini model ID may appear in a distributed file" becomes "A Gemini model ID may appear only in `.tarnished/review-agy.json` (template and workspace mirror), tests/fixtures, and design/review records" |
| `AGENTS.md` §3 | One clause: `.tarnished/review-agy.json` needs no block, because `.tarnished/` is tracked |
| `AGENTS.md` §6 | Gating bullet names both `agy` destinations; the hash bullet adds "#339 recorded `2942806` in `tests/fixtures/refresh-assets.pre-339.sh`" |
| `AGENTS.md` §7 | Adds `.tarnished/review-agy.json ≡ templates/agy/.tarnished/review-agy.json` |
| `.claude/skills/review/SKILL.md` ≡ template | §D5 |
| `.claude/skills/_shared/delegation/SKILL.md` ≡ template | §D5 |
| `.agents/skills/review/SKILL.md` ≡ `templates/codex/...` | §D5 |
| `.agents/skills/flow/references/execution-agy.md` ≡ `templates/codex/...` | §D5 |
| `.tarnished/workflows/review.md` ≡ `templates/agent-workflows/...` | §D5 |
| `.claude/scripts/review-agy.sh` ≡ template | §D4 header + code |
| `.codex/config.toml` ≡ template | §D1 |
| `templates/codex/AGENTS.md` (copy-once, new projects only) | Foundation Maintenance: "… / applicable `.agents/mcp_config.json` / applicable `.tarnished/review-agy.json` files" |
| `templates/agy/plugin.sh` header | Lists the review configuration among the plugin's files |
| `docs/setup.md` (Antigravity CLI) | Intro: "no repository-level `agy` settings" becomes "one repository-level setting: the external-review model and effort in `.tarnished/review-agy.json` (shipped: Gemini Neon at high effort); interactive model, effort and permissions stay in `~/.gemini/antigravity-cli/settings.json`". Reviewer paragraph: what is passed, the `init.model` confirmation, the label, how to change the value (§D3 "Downstream edits"), the API-key caveat (research A10), and how to unset a value. Verification-status note: update only items exercised in Step 10, with the evidence recorded in the PR. Prose only, never the model id (FR-9) |
| `docs/maintenance.md` | Ownership table and catalog paragraph list `.tarnished/review-agy.json` beside `.agents/mcp_config.json`. The #336 subsection gains a #339 paragraph (the `2942806` hash; until replaced, the configuration is not installed and reviews use `agy`'s defaults; commit the file after `--refresh`) |
| `docs/design/shared/*` | Regenerated in this design commit |

`README.md`, `CLAUDE.md` templates and `agent-profile.json` contain no statement of either rule and are unchanged. `docs/design/#336/*` and `docs/review/*` are frozen records and are not edited.

### D7: Tests

- **`tests/reviewer_config.bats` (new):**
  1. `.codex/config.toml` ≡ template, `model = "gpt-6.3-astra"`, `model_reasoning_effort = "high"`.
  2. No tracked file outside `docs/design/`, `docs/review/` and `tests/` contains `gpt-6-astra`.
  3. NFR-1/FR-9 guard: tracked files matching `gemini-[A-Za-z0-9]` are only the two `review-agy.json` copies plus the excluded trees. The pattern does not match `~/.gemini`, `GEMINI_API_KEY` or `"gemini"`.
  4. A `gpt-[0-9]` id appears outside the excluded trees only in the two `.codex/config.toml` copies (NFR-1 for Codex).
  5. The shipped `review-agy.json` passes the runner's own validation and consistency rule. Run through the runner with a mock `agy`, so the rules are not duplicated in the test.
- **`tests/review_agy.bats` (extended).** The mock echoes the value after `--model` as `init.model`; `MOCK_INIT` still overrides it. Cases:
  - absent file → the existing argv test, unchanged; meta `config: "absent"`, `model_confirmed: false`, `model` / `effort` as before;
  - shipped file committed in the worktree → argv contains `--model gemini-4-neon-high` and `--effort high` exactly once each as adjacent pairs, and still none of `-p`, `--print`, `--prompt`, `--mode`, `--dangerously-skip-permissions`; meta values; label fields;
  - model only, effort only, both `null`, `{}`;
  - invalid table, each → exit 4, `CONFIG_INVALID`, the mock never invoked (no `argv` file), empty stdout, meta written: leading `-`, whitespace, embedded newline (`"a\n--mode"`), trailing newline (`"a\n"`), 129 characters, number, array, empty string, effort `ultra` / `HIGH`, unknown key, non-string `$comment`, array top level, two JSON values, malformed JSON, 4097 bytes, symlink file, symlinked `.tarnished`, directory at the path;
  - contradiction `x-low` + `high` → exit 4;
  - unreadable (chmod 000; skipped as root) → exit 0, defaults, warning;
  - mock rejects the model (exit 1, ERROR result, no `init`) → exit 4, hint and `error` printed;
  - `init.model` different or missing → exit 4, `MODEL_MISMATCH`;
  - the configuration comes from `--worktree`, not from the cwd (run from a directory holding a different file), and from a linked worktree's own checkout;
  - `~/.gemini/antigravity-cli/settings.json` is byte-identical after a configured run;
  - a configured run on a clean worktree is exit 0, so reading the file is not a detected change.
- **`tests/agent_definition.bats`:** the `agy destinations` expectation. The existing parity test and the "template source + derived row" test then cover the new destination.
- **`tests/plugin_agy.bats`:**
  - an `--agy` scaffold installs the file byte-identically;
  - it is not hash-tracked in the manifest;
  - `git check-ignore` reports it as not ignored in the generated project;
  - Claude-only and Codex-only scaffolds have no such file;
  - the existing "gitignore marker blocks are byte-identical" test stays as it is.
- **`tests/refresh_assets.bats`** (upstream fixture gains `templates/agy/.tarnished/review-agy.json`):
  - installed when the ids name `agy`;
  - never installed in Claude-only or Codex-only projects;
  - an edited copy is backed up, then replaced;
  - B1: a user-authored copy in a project without `agy` survives with no backup and no state entry;
  - workspace shape (unrendered profile) leaves it alone;
  - the pre-#339 fixture is the hash recorded in `refresh-legacy.json`, and earlier entries are kept;
  - the pre-#339 updater against the new upstream installs no `review-agy.json` and nothing else wrong.
- **`tests/setup_upgrade.bats`:** `--refresh` and root `--upgrade` replace the #336 updater in an `agy` project and install `.tarnished/review-agy.json`, with a backup of a pre-existing differing copy.
- `plugin_tracking.bats` and `plugin_idempotency.bats` cover the new copy automatically.

### Compatibility (NFR-3)

- **Projects without `agy`.** Nothing is installed. Only the always-installed runner changes, and without a configuration it behaves as before.
- **Projects with `agy`** behave as before until `--refresh` installs the configuration and it is committed (§D3).
- **Markers.** No `.gitignore` marker, `post.sh` marker or catalog row changes.
- **Older checkouts.** A manifest is unaffected (the file is excluded). An older Tarnished checkout's updater simply does not know the destination.

### Edge cases

- **Branch deletes the file.** That branch is reviewed with `agy`'s defaults, labelled as such: absent → defaults. This is FR-6 by design.
- **Branch sets an invalid value.** Exit 4, never a review. The author must fix it, so a broken configuration cannot pass silently.
- **API-key authentication** with the shipped id. Unverified (A10). If `agy` rejects the id, exit 4; set `model` to `null` to use the provider default. Documented.
- **`agy` renames or retires `gemini-4-neon-high`.** Exit 4 with `agy`'s error and the hint. The fix is a one-line edit of the single declaration site, validated with `agy models` plus one runtime run.
- **A developer's own `.tarnished/review-agy.json` before adding `agy` with `--agy`.** `copy_with_confirm` asks, or applies the non-interactive default. From then on the refresh contract applies.

### Performance

There is one extra `jq` invocation on a file of at most 4 KiB per run, and nothing else.

## Decisions the issue did not settle

The orchestrator review should focus on these, made by the designer:

1. **Path `.tarnished/review-agy.json`**, chosen because it is already tracked in every project (§D2). An `.agents/` path would need a `.gitignore` re-include that existing projects never receive, which silently breaks FR-6.
2. **JSON read with `jq`**, not TOML (§D2).
3. **Catalog id plus `effort`** (`gemini-4-neon-high` + `high`), not base id plus effort, together with the consistency rule (§D2; research A1–A8).
4. **The runner reads the file**, and `/review` reads only the meta file. One parser, one validation site.
5. **Unreadable means defaults with a warning; malformed means exit 4.** FR-3 lists "unreadable" among the defaults, which is read literally as a permission or I/O failure. A file that exists but cannot be parsed counts as a value that "fails validation". A symlinked file or parent counts as invalid.
6. **The configuration is read after the probe**, so exit 3 keeps meaning "unavailable" regardless of the branch.
7. **The meta file gains two additive fields** (`config`, `model_confirmed`), even when the configuration is absent. Everything the acceptance criterion "behaves exactly as before" observes is unchanged: argv, settings, stdin, exit codes, the `model` / `effort` values and the label. Only the meta file's key set grows. If a strict byte-identical meta file is required, omit the two fields when `config` is `absent`. That is a one-line change and does not affect the rest of the design.
8. **A new `tests/reviewer_config.bats`** holds the repository-wide ID guards (NFR-1, FR-9 acceptance) instead of a manual grep.
9. **The `docs/setup.md` verification-status note** is updated only for checklist items that Step 10 actually exercises, with the evidence recorded in the PR.
