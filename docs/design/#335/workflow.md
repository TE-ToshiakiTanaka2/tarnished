# Workflow: #335 Generalize agent selection: independent primary/reviewer and vendor-neutral .agents assets

Design: [design.md](./design.md) · Interfaces: [api-spec.md](./api-spec.md) · Decision flows: [flowchart.md](./flowchart.md)

## Implementation Steps

### Step 1: Agent definition library
- **Action**: Create `scripts/lib/agents.sh` with:
  - the marked parity block: `AGENT_DEFINITIONS`, `SHARED_AGENT_DESTINATIONS`, `AI_PROFILE_LEGACY_VALUES`;
  - the constants `SHARED_AGENT_ASSETS_SOURCE` and `AGENT_REVIEW_NONE`;
  - a double-source guard;
  - the accessors `agent_ids`, `agent_optional_ids`, `agent_is_known`, `agent_field`, `agent_ids_json` and `agent_ids_text`.

  Source it from `scripts/lib/common.sh` after the `print_*` helpers. Follow `.claude/rules/shell.md`: shebang, `local`, `readonly`, `[[ ]]`, quoting.
- **Files**: `scripts/lib/agents.sh` (new), `scripts/lib/common.sh`
- **Depends on**: —
- **Done when**: `source scripts/lib/common.sh` exposes the accessors. Sourcing twice does not error. A unit test in `tests/agent_definition.bats` asserts the accessor outputs for both shipped rows and the rejection of `none` / unknown ids.

### Step 2: Selection resolver and mappers
- **Action**: Add `agent_selection_resolve`, `agent_selection_from_legacy` and `agent_selection_from_options` to `agents.sh`. They implement every rule in design §Data Flow 1–3 and flowchart §1–2, emit the selection JSON with `jq -n`, and report errors with the exact texts in api-spec §Error Handling.
- **Files**: `scripts/lib/agents.sh`
- **Depends on**: Step 1
- **Done when**: Table-driven tests in `tests/agent_selection.bats` pass:
  - every row of design §Data Flow 2, for each legacy and new invocation listed there;
  - every resolver error;
  - the default-reviewer rule;
  - `agent_selection_from_options` over the inputs: legacy profile, new profile, unrendered placeholders, invalid ids (exit 1), a subset of the three keys (exit 1), and manifest options in both shapes;
  - the `ai_profile` consistency rule. The row-6 ids with `dual` give `dual: true` and the dual displays. The same ids with `claude-main` give row 3. `dual` with row-2 or row-4 ids exits 1. `codex-main` with primary `claude` exits 1. An absent `ai_profile` derives the projection.
  - The mapping of every §Data Flow 2 row through `agent_selection_from_options`, starting from the resolver output projected into an options object, returns exactly the resolver JSON.

### Step 3: Profile template, placeholder rendering and workspace mirror
- **Action**:
  - Insert the three identifier lines into `templates/agent-workflows/.tarnished/agent-profile.json` and copy the file byte-for-byte to `/workspace/.tarnished/agent-profile.json`.
  - Extend `replace_placeholders` with the three optional arguments, id validation and the `installed_agents` fragment rendering.
  - Do not touch any other file in its list.
- **Files**: `templates/agent-workflows/.tarnished/agent-profile.json`, `.tarnished/agent-profile.json`, `scripts/lib/common.sh`
- **Depends on**: Step 1
- **Done when**:
  - The unrendered template parses with `jq`.
  - A rendered profile for each §Data Flow 2 row parses, and has exactly the documented values and array.
  - A five-argument call still renders today's legacy keys, plus default ids.
  - An invalid id makes `replace_placeholders` return 1 without modifying any file.
  - `scripts/verify-mirrors.sh` reports OK for `tarnished: agent-profile.json`.

### Step 4: Manifest validation and maintenance read-back
- **Action**:
  - Make `manifest_options_valid` definition-driven, and accept both shapes per api-spec §manifest.sh.
  - `infer_scaffold_options` emits the identifier keys at root scope only. Legacy keys stay byte-identical to today's inference.
  - `populate_setup_state_from_manifest` and `stage_render_placeholders` use the source order in flowchart §2 and `apply_agent_selection`. Each source is evaluated as one object, so `ai_profile` is read together with its identifier keys. `manifest_options_valid` calls `agent_selection_from_options` when any identifier key is present, which enforces both "all three or none" and `ai_profile` consistency.
  - Emit the profile warning `agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields`.
  - Add the three new globals to the `declare -p` list in `stage_distribution`.
  - Remove `derive_agent_names`, `derive_agent_names_pair` and `configure_ai_profile`, after migrating their callers to `apply_agent_selection`.
- **Files**: `scripts/lib/manifest.sh`, `setup.sh`
- **Depends on**: Steps 2, 3
- **Done when**:
  - `tests/manifest.bats` covers a legacy-shape manifest (accepted), a new-shape manifest (accepted, including row 6: `dual` with claude/none/[claude, codex]), and rejection of each of:
    - an unknown id;
    - a wrong-typed `installed_agents`;
    - duplicates;
    - primary = reviewer;
    - primary ∉ installed;
    - only one or two of the three identifier keys;
    - `dual` with row-2 or row-4 ids;
    - `codex-main` with primary `claude`.
  - **Read-back round-trip (crafted inputs).** For each §Data Flow 2 row 1–6, write a manifest whose `scaffold_options` are that row's documented values. `populate_setup_state_from_manifest` must yield exactly that row's globals: `AI_PROFILE` (row 6 = `dual`, row 3 = `claude-main`), both display strings, `CODEX_ENABLED`, and the three ids. The same holds with the manifest's identifier keys removed and the row's profile in place, which covers source step 2. A profile carrying `dual` with row-2 ids warns and yields the dual selection.
  - The existing "unknown profiles and nonboolean flags" test passes.
  - `tests/setup_upgrade.bats` and `tests/setup_create_manifest.bats` pass unchanged.

### Step 5: CLI, prompt, plugin loading and console output
- **Action** in `setup.sh`:
  - Add the globals `AI_PRIMARY_REQUESTED`, `AI_REVIEW_REQUESTED`, `AI_INSTALL_REQUESTED`, `AI_PRIMARY_ID`, `AI_REVIEW_ID` and `AI_INSTALLED_AGENTS`.
  - Parse `--primary` and `--reviewer`. Replace the dedicated `--codex)` branch with generic `--<optional id>` handling placed before the unknown-option error.
  - Validate through `resolve_cli_agent_selection`. Generalize the maintenance-mode rejections and the add-module warnings/resets.
  - Extend `scaffold_flags_supplied`.
  - Generalize step 5 of `load_selected_plugins` over `agent_optional_ids`.
  - Replace `prompt_ai_profile_selection` with `prompt_agent_selection`. Apply the final selection before the summary.
  - Update the summary, banner and `show_help` (static part plus the generated Available Agents block).

  In `common.sh`, generate the agent lines of `show_interactive_mode_error`.
- **Files**: `setup.sh`, `scripts/lib/common.sh`
- **Depends on**: Steps 2, 4
- **Done when**:
  - In `tests/agent_selection.bats`, the four FR-2 acceptance invocations scaffold successfully and record the documented profile and manifest values.
  - Each contradiction and unknown id exits 1 with its message.
  - The maintenance modes reject the new options, and add-module warns and resets them.
  - The TTY prompt yields claude/none on Enter/Enter and claude/codex on Enter/Enter with `--codex`.
  - The non-TTY defaults match legacy.
  - `--help` lists `--primary`, `--reviewer` and the generated agents.

### Step 6: Shared `.agents` assets — helpers, Codex plugin, neutral content
- **Action**:
  - Add `install_shared_agent_assets` and `ensure_shared_agent_gitignore` to `common.sh`.
  - Refactor `templates/codex/plugin.sh` to call them (api-spec §codex/plugin.sh). Keep the gitignore block order (`.codex` then `.agents`) and the marker strings unchanged.
  - Neutralize the wording of the six `templates/codex/.agents/skills/*/SKILL.md` files. Leave frontmatter `name:` and the trigger lists unchanged, apart from neutralizing "asks Codex" in `implement`.
  - Split `flow/references/execution.md` into the shared file and the new `execution-codex.md`.
  - Rewrite `templates/codex/AGENTS.md` per design D4. Keep the existing placeholders, and move the `$skill` / bypass-flag text into `execution-codex.md`.
  - Replace the "If Codex CLI is the primary agent" / "If Codex CLI is the review agent" sentences with the canonical role rule (design §Data Flow 7) verbatim. Put the same text verbatim in the shared `execution.md`. Wrap it in both files between the comment lines `<!-- role-rule:start -->` and `<!-- role-rule:end -->`.  - Leave `agents/openai.yaml` untouched.
  - Mirror the `.agents` changes to `/workspace/.agents`.
- **Files**: `scripts/lib/common.sh`, `templates/codex/plugin.sh`, `templates/codex/AGENTS.md`, `templates/codex/.agents/skills/**`, `.agents/**`
- **Depends on**: Step 1
- **Done when**:
  - `tests/plugin_tracking.bats` and `tests/plugin_idempotency.bats` (Codex) pass.
  - A new test shows that a second `install_shared_agent_assets` call in the same run copies nothing.
  - A `--codex` scaffold produces the same file set and the same `.gitignore` bytes as before.
  - `grep -rn "Codex equivalent\|Codex lifecycle execution" templates/codex/.agents` returns nothing.
  - `grep -n "If Codex CLI is the" templates/codex/AGENTS.md` returns nothing.
  - A rendered `--ai-profile dual` `AGENTS.md` contains the role rule with rule 1 (`ai_profile` is `dual` …) ahead of the identifier-key rule.
  - `verify-mirrors.sh` reports OK for `codex: .agents skills`.

### Step 7: Refresh gating, legacy helper hash, old-updater fixture
- **Action**:
  - In `templates/core/.devcontainer/scripts/refresh-assets.sh`, add the parity block and replace `codex_selected` with `agent_enabled`, `legacy_codex_evidence`, `shared_assets_enabled` and `row_gated_off` (design §Data Flow 5, flowchart §3). The gating must not add any `exit 1` path, and the invalid-profile warning text stays the same.
  - Copy the file byte-for-byte to `/workspace/.devcontainer/scripts/refresh-assets.sh`.
  - Append the `0860b09` / `dfdee22…` entry to `scripts/lib/refresh-legacy.json :: helper_hashes`.
  - Save `git show c0dd635:templates/core/.devcontainer/scripts/refresh-assets.sh` verbatim as `tests/fixtures/refresh-assets.pre-335.sh`.
- **Files**: `templates/core/.devcontainer/scripts/refresh-assets.sh`, `.devcontainer/scripts/refresh-assets.sh`, `scripts/lib/refresh-legacy.json`, `tests/fixtures/refresh-assets.pre-335.sh`
- **Depends on**: Step 1 (block content)
- **Done when**:
  - `tests/agent_definition.bats` shows the marked blocks are byte-identical.
  - The `tests/refresh_assets.bats` gating matrix passes over profile shape (absent, legacy, new, unrendered, invalid) × evidence (manifest flag, `.codex/config.toml`, `.agents/skills`). It asserts which `.codex/config.toml` / `.agents/skills` rows run, that unknown ids are ignored, and that the existing "Codex assets follow profile capability" test is green.
  - The fixture's sha256 equals the new `refresh-legacy.json` entry.
  - `verify-mirrors.sh` reports OK for `devcontainer: refresh-assets.sh`.

### Step 8: Reviewer table and the three lifecycle levels
- **Action**:
  - Rewrite `templates/claude/.claude/skills/review/SKILL.md` Phase 2 as the reviewer table and identifier ladder (api-spec §Reviewer table). Move the Codex invocation and label text verbatim into the row, keep Phase 3C, and keep the `argument-hint` and flags.
  - Align `templates/agent-workflows/.tarnished/workflows/review.md` and `templates/codex/.agents/skills/review/SKILL.md`. In the latter, step 4 references the role rule ("distinct from the primary agent as resolved by the role rule in `execution.md`; in `dual`, the active session's agent"), and an "any installed external review CLI that is not the active session's agent" step precedes the existing fresh-context / self-review fallback (design §Data Flow 6).
  - Update `_shared/delegation/SKILL.md`. Change the external-reviewer channel. Resolve `"primary"` / `"review"` through the role rule: `dual` first (the active dispatcher, keeping the existing dual model rule), then the identifier keys, then the legacy display table. Add the identifier-key and dual rows to the resolution table.
  - In `.tarnished/workflows/README.md`:
    - rename the "Codex projection" level to ".agents projection";
    - add a "Which role you hold" section that carries the canonical role rule verbatim between the same comment markers.
  - In `.tarnished/workflows/review.md`:
    - rung 1 reads "distinct from the primary agent (role rule; in `dual`, the active session's agent)";
    - rung 2 reads "an installed external review CLI that is not the active session's agent";
    - rung 3 keeps the fresh-context fallback.
  - Mirror all of this to the workspace trees.
- **Files**: `templates/claude/.claude/skills/{review/SKILL.md,_shared/delegation/SKILL.md}`, `templates/agent-workflows/.tarnished/workflows/{review.md,README.md}`, `templates/codex/.agents/skills/review/SKILL.md`, and their workspace mirrors
- **Depends on**: Steps 3, 6 (the profile keys and the neutral `.agents` wording it references)
- **Done when**:
  - `tests/agent_definition.bats` confirms every reviewer-table id is a known agent.
  - The Codex row's exec/builtin commands and the artifact label are textually identical to the pre-change Phase 3A/3B text (`git diff` review).
  - `tests/agent_definition.bats` asserts that the spans between `<!-- role-rule:start -->` and `<!-- role-rule:end -->` are byte-identical in three files: `templates/agent-workflows/.tarnished/workflows/README.md`, `templates/codex/.agents/skills/flow/references/execution.md` and `templates/codex/AGENTS.md`. This is a parity check, like the definition block, not a wording assertion.
  - A walkthrough of the four dual cases in design §Data Flow 6 against the rewritten review texts, recorded in the PR, reaches the tabulated result in each case:
    - Claude session → rung 3 Codex, or `code-reviewer`;
    - Codex session → fresh-context fallback;
    - hand-edited `codex` reviewer, both sessions.
  - `verify-mirrors.sh` is all OK.

### Step 9: Cross-version and equivalence tests
- **Action**: Add the FR-3 and FR-9 tests described in design D6:
  - `tests/agent_selection.bats`: the legacy ≡ new tree pairs and the golden selection values per legacy invocation.
  - `tests/agent_selection.bats`: the scaffold read-back round-trip for every §Data Flow 2 row 1–6 (design D6 item 4).
    1. Scaffold the row and capture the resolver JSON `S`.
    2. `agent_selection_from_options` on the manifest's `scaffold_options` and on the rendered profile must each equal `S`.
    3. After `populate_setup_state_from_manifest`, the globals must equal `S`'s fields.
    4. `--create-manifest` after deleting the manifest must reproduce identical `scaffold_options`.
    5. `--upgrade` must keep `ai_profile` and the identifier keys unchanged, with `dual` for row 6.
  - `tests/setup_maintenance.bats` / `tests/setup_upgrade.bats`: the pre-#335 fixture projects (legacy profile bytes, legacy manifest, fixture updater) under `--refresh`, `--upgrade` and `--create-manifest`.
  - `tests/refresh_assets.bats`: the fixture updater against new profiles for every row of §Data Flow 2.
  - `tests/setup_mise_scaffold.bats`: the post.sh order for rows 3 and 5.
- **Files**: `tests/agent_selection.bats`, `tests/setup_maintenance.bats`, `tests/setup_upgrade.bats`, `tests/refresh_assets.bats`, `tests/setup_mise_scaffold.bats`
- **Depends on**: Steps 5, 6, 7
- **Done when**:
  - Every new test passes. The full bats suite passes (`bats tests/`).
  - The round-trip holds for all six rows. Row 6 reads back with `dual: true` / `ai_profile: dual` / `Claude Code + Codex CLI` / `Cross-agent review`, and row 3 with `dual: false` / `claude-main` / `Claude Code` / `Manual review`. This holds from the manifest and from the profile alone.
  - No pre-existing test needed a semantic change. Message-text updates for generalized rejections, if any, are listed in the PR.

### Step 10: Documentation (FR-8)
- **Action**:
  - `docs/setup.md`: the new options, the selection table (design §Data Flow 2), the legacy mapping, `--reviewer none` semantics and the neutral shared `.agents` assets.
  - `docs/maintenance.md`: no manual migration is needed, the identifier keys are optional, the updater legacy hash, and the residual old-updater/`agy` note from design D4.
  - Repository `AGENTS.md`: line 9 execution pointer; §3 ("shared `.agents` skills", marker unchanged); §4 (shared-asset source in `templates/codex/`, installed through the helpers, plus `scripts/lib/agents.sh`); §5 (agent CLI blocks); §6 (capability gating, the parity block and its test, the legacy helper hash rule); §7 (unchanged pairs).
  - `templates/claude/CLAUDE.md`: the `.tarnished/` and `AGENTS.md` lines and the "Claude Code and Codex CLI are installed…" sentence, worded neutrally. "When Claude Code is the primary agent …" becomes "When Claude Code holds the primary role under the role rule in `.tarnished/workflows/README.md` (in a `dual` profile it always does) …". Placeholders unchanged.
  - Confirm that the shared design snapshot written by `/design` still matches the code.
- **Files**: `docs/setup.md`, `docs/maintenance.md`, `AGENTS.md`, `templates/claude/CLAUDE.md`, `docs/design/shared/*` (verify only)
- **Depends on**: Steps 5–8
- **Done when**: Every FR-8 target is updated, and `grep -n "Codex entrypoint\|Codex projection" docs/setup.md templates/claude/CLAUDE.md templates/agent-workflows` returns nothing that misdescribes the shared assets.

### Step 11: Final verification
- **Action**:
  - Run `scripts/verify-mirrors.sh`, `shellcheck` on every changed shell file, and `bats tests/`.
  - Run the one-off base comparison:
    1. `git worktree add /tmp/base c0dd635`.
    2. For each legacy invocation (none, `--ai-profile claude-main`, `--codex`, `--ai-profile claude-main --codex`, `--ai-profile codex-main`, `--ai-profile dual`), with `--lang rust -y` and a fixed project name, scaffold once with the base and once with the branch.
    3. Compare the two results with `diff -r`.
  - Check every difference against the allow-list in design D6 (3): the profile identifier lines; manifest version/commit/timestamp and new keys; files whose template source changed on this branch.
- **Files**: — (results recorded in the PR body)
- **Depends on**: Steps 1–10
- **Done when**: All checks are green, and the base comparison shows no difference outside the allow-list.

## Task Dependencies

- Step 2 depends on Step 1 (accessors).
- Step 3 depends on Step 1 (`agent_is_known` for id validation).
- Step 4 depends on Steps 2 and 3 (resolver and render arguments).
- Step 5 depends on Steps 2 and 4 (resolver and `apply_agent_selection`).
- Step 6 depends on Step 1 (`agent_field reads_shared`). It is independent of Steps 2–5.
- Step 7 depends on Step 1 (block content). It is independent of Steps 2–6.
- Step 8 depends on Steps 3 and 6 (profile key names and neutral `.agents` wording).
- Step 9 depends on Steps 5, 6 and 7.
- Step 10 depends on Steps 5–8. Step 11 is last.
- Parallelizable after Step 1: {2 → 3 → 4 → 5}, {6}, {7}. Step 8 can start once 3 and 6 land.

## Test Strategy

### Unit Tests
- **`agents.sh` accessors and resolver.** Every selection row, every error message, the default-reviewer rule, and legacy and options mappers including unrendered and invalid inputs. Pure functions, so they need no filesystem.
- **`ai_profile` consistency in `agent_selection_from_options`.** Covers:
  - the row-6 ids with `dual` giving the dual selection, and with `claude-main` giving row 3;
  - `dual` with non-row-6 ids, and `codex-main` with primary `claude`, both returning 1;
  - a subset of the identifier keys returning 1;
  - an absent `ai_profile`, from which the projection is derived.
- **`replace_placeholders`.** Id rendering, JSON validity of the rendered and unrendered profile, fail-closed on invalid ids, and five-argument compatibility.
- **`manifest_options_valid`.** Both shapes, plus each rejection.
- **Shared-asset helpers.** The `reads_shared=false` no-op, the once-per-run guard, the unchanged gitignore marker and contents, and a missing source warning while returning 0.
- **`refresh-assets.sh` gating.** The matrix in Step 7. Unknown ids are ignored. Failure paths stay warn-and-exit-0.

### Integration Tests
- **FR-2 acceptance scaffolds.** The four required invocations record the documented values.
- **FR-3.** Legacy ≡ new-option tree pairs (`diff -r`) and the golden selection values per legacy invocation.
- **FR-4.** `--upgrade` and `--create-manifest` with legacy-shape and new-shape manifests. A legacy manifest combined with a new-shape profile.
- **Read-back round-trip (FR-3/FR-4/NFR-1).** Every §Data Flow 2 row goes scaffold → `agent_selection_from_options` (manifest) ≡ `agent_selection_from_options` (profile) ≡ resolver JSON. The globals after `populate_setup_state_from_manifest` match. `--create-manifest` and `--upgrade` reproduce the same `scaffold_options`. Rows 3 and 6 stay distinct.
- **Role-rule parity (FR-6).** The marked role-rule spans in `README.md`, `execution.md` and `AGENTS.md` are byte-identical.
- **FR-1 parity.** Marked-block byte identity, reviewer-table ids, catalog destinations, and an optional agent's template and `plugin_name`.
- **FR-9 cross-version.** The pre-#335 fixture under `--refresh`, `--upgrade` and `--create-manifest`; the fixture updater against new-profile projects; container-start refresh (`refresh-assets.sh` direct) on the fixture.
- **Mirrors.** `scripts/verify-mirrors.sh` (CI `asset-parity.yml`).

### Edge Cases
- `--primary claude --reviewer claude`; `--primary none`; `--reviewer` without a value; `--primary` given twice (last wins, as with other value options).
- `--ai-profile codex-main --reviewer none` (contradiction); `--ai-profile claude-main --reviewer codex` (accepted); `--ai-profile dual --primary claude` (rejected); `--primary codex --codex` (accepted).
- `--codex --reviewer none` (row 3) and `--primary codex --reviewer none` (row 5): the profile shows `Manual review`; Codex assets are installed and refreshed; `/review` resolves by availability.
- Profile with `installed_agents` unrendered (workspace mirror): refresh falls back to evidence, the same as today.
- Profile whose ids disagree with its display strings: ids win. A manifest with legacy keys only combined with a profile that has ids: the profile wins.
- Profile whose ids disagree with its `ai_profile` (e.g. `dual` with row-2 ids): warning, and the legacy fields win, so the selection is dual. The same inconsistency in a manifest is rejected.
- Dual project, Codex session: role rule 1 makes Codex primary. `/review` skips its own CLI and uses the fresh-context fallback. Dual project, Claude session: Codex reviews at rung 3, as today.
- A hand-edited profile with an unknown id (e.g. `agy` before #336): setup warns and uses legacy; refresh ignores the id and keeps evidence-based capabilities.
- Monorepo: identifier keys only in the root manifest. Module manifests are unchanged.
- An installed optional agent whose template is missing in an older `--target-version` distribution: warning, and staging continues.
