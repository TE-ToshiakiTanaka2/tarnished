# Workflow: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

Read [design.md](design.md) first. [research.md](research.md) has the evidence levels for every vendor fact. CI does not run bats, and bats, shellcheck and python3 are not installed in the dev container. Run bats locally with `npx bats tests/`, run shellcheck through `npx shellcheck` or a container if available, and report the results in the PR. `scripts/verify-mirrors.sh` is enforced in CI (`asset-parity.yml`).

Keep every mirrored pair byte-identical **within the same step**: edit the template first, then copy it over the workspace file.

## Implementation Steps

### Step 1: Codex bump and repository guards (FR-1, NFR-1)

- `templates/codex/.codex/config.toml`: `model = "gpt-6.3-astra"` and the new header comment (design §D1). Copy it over `.codex/config.toml`.
- New `tests/reviewer_config.bats`, cases 1–4 of design §D7: Codex pin and parity, no `gpt-6-astra`, the Gemini-id guard and the GPT-id guard, over `git ls-files` minus `docs/design/`, `docs/review/` and `tests/`. Case 5 is added in Step 6.
- Done when:
  - `cmp .codex/config.toml templates/codex/.codex/config.toml` succeeds;
  - `git grep -n gpt-6-astra -- . ':!docs/design' ':!docs/review' ':!tests'` prints nothing;
  - `npx bats tests/reviewer_config.bats` passes. The Gemini guard passes vacuously until Step 2 adds the only allowed copies.

### Step 2: The `agy` review configuration file (FR-2)

- Create `templates/agy/.tarnished/review-agy.json` with the exact shipped content in design "Type Definitions", and copy it to `.tarnished/review-agy.json`.
- Add the `agy: .tarnished/review-agy.json` pair to `scripts/verify-mirrors.sh`, in the "Antigravity CLI (agy)" section.
- Done when:
  - `jq -e '.model == "gemini-4-neon-high" and .effort == "high" and (keys | sort) == ["$comment","effort","model"]'` succeeds on both files;
  - `scripts/verify-mirrors.sh` passes and lists the new pair;
  - the Step 1 Gemini guard still passes, with these two files as the only matches.

### Step 3: Agent definition, manifest exclusion, updater migration (FR-7, FR-8)

Depends on Step 2: the template source must exist for the derived-row test.

- Save `tests/fixtures/refresh-assets.pre-339.sh` from `git show 2942806:templates/core/.devcontainer/scripts/refresh-assets.sh` **before** editing the updater. Its sha256 must be `2b1d7f101fb740485bc0619f810c8931c170925241f629a30dbca149a7b73fc6`.
- Change the `agy` record to `"agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json,.tarnished/review-agy.json"` in `scripts/lib/agents.sh` and in the definition block of `templates/core/.devcontainer/scripts/refresh-assets.sh`. Copy the updater over `.devcontainer/scripts/refresh-assets.sh`. No other updater line changes.
- Append the #336 entry to `scripts/lib/refresh-legacy.json :: helper_hashes` (design §D3). Keep the existing entries.
- Add `".tarnished/review-agy.json"` to `MANIFEST_EXCLUDE_GLOBS`, in the "Agent-owned refresh destinations" group of `scripts/lib/common.sh`.
- Update the `agy destinations` expectation in `tests/agent_definition.bats`.
- Done when:
  - `npx bats tests/agent_definition.bats` passes: the definition-block parity, "every agent destination has a template source and a derived updater row" and the accessor tests;
  - `sha256sum` of the two updater copies are equal;
  - `git diff 2942806 -- templates/core/.devcontainer/scripts/refresh-assets.sh` touches only the `agy` record line.

### Step 4: Scaffold install (FR-7)

- `templates/agy/plugin.sh :: plugin_copy`: `mkdir -p "${target_dir}/.tarnished"` and `copy_with_confirm` of `.tarnished/review-agy.json`, next to the `mcp_config.json` copy. Mention the file in the header comment. Follow `.claude/rules/shell.md`.
- Extend `tests/plugin_agy.bats` (design §D7).
- Done when:
  - `npx bats tests/plugin_agy.bats tests/plugin_tracking.bats tests/plugin_idempotency.bats tests/agent_selection.bats` passes;
  - in an `--agy` scaffold, `cmp` against the template succeeds, `git check-ignore .tarnished/review-agy.json` exits 1 (not ignored), and the manifest has no entry for the file;
  - Claude-only and `--codex` scaffolds contain no `.tarnished/review-agy.json`;
  - the existing "gitignore marker blocks are byte-identical" test is unchanged and passes.

### Step 5: Refresh and upgrade behaviour (FR-7, FR-8, NFR-3)

Depends on Steps 3 and 4.

- `tests/refresh_assets.bats`: add `templates/agy/.tarnished/review-agy.json` to the agy upstream fixture, then add the cases in design §D7. They cover: installed when the ids name `agy`; never installed in Claude-only or Codex-only projects; backup then replace; the B1 user file kept; workspace shape; the pre-#339 hash recorded; the pre-#339 updater against the new upstream.
- `tests/setup_upgrade.bats`: `--refresh` and root `--upgrade` replace the #336 updater (fixture `pre-339`) in an `agy` project, install `.tarnished/review-agy.json` and back up a differing copy.
- Done when `npx bats tests/refresh_assets.bats tests/setup_upgrade.bats tests/manifest.bats` passes, including the existing #336 cases unchanged, and the manifest-exclusion test covers the new destination.

### Step 6: Reviewer runner (FR-3, FR-4, FR-5, FR-6, NFR-2)

Independent of Steps 3–5; depends on Step 2 for the fixture content.

- `templates/claude/.claude/scripts/review-agy.sh`, per design §D4 and [api-spec.md](api-spec.md):
  - constants `AGY_REVIEW_CONFIG`, `AGY_REVIEW_CONFIG_MAX_BYTES=4096`, the model pattern, and the effort values (`readonly -a`);
  - `resolve_review_config`, called after the probe and before `build_settings`;
  - the `model_args` array;
  - `MODEL_LABEL` / `EFFORT_LABEL`;
  - the `init.model` check after the `permission_mode` check;
  - the no-init hint;
  - `write_meta` with `config` and `model_confirmed`;
  - the new header paragraph and exit-4 list.

  Keep `set -euo pipefail`, quoting, `[[ ]]`, `local`, the 100-column limit, and no `eval`. Copy the file over `.claude/scripts/review-agy.sh`.
- Extend `tests/review_agy.bats` (design §D7). The mock emits `init.model` from `--model`. Add `reviewer_config.bats` case 5, which validates the shipped file through the runner.
- Done when:
  - `npx bats tests/review_agy.bats tests/reviewer_config.bats` passes;
  - every pre-existing `review_agy.bats` test passes. The only edit to an existing test is the exact meta JSON in "success prints exactly the response and writes the metadata", which gains `"config":"absent","model_confirmed":false`;
  - the absent-configuration argv test still forbids `--model` and `--effort`;
  - `bash -n` and shellcheck are clean.

### Step 7: Skills and projections (FR-4, FR-9, NFR-1)

Depends on Step 6, because the texts describe the runner's meta fields.

- `templates/claude/.claude/skills/review/SKILL.md`: the `agy` row (source and label columns), the Phase 2 paragraph and the `roles.external-reviewer` sentence, Phase 3D steps 3–4, the Phase 4 label example, and the Error Handling `agy` sub-bullet (design §D5).
- `templates/claude/.claude/skills/_shared/delegation/SKILL.md`: the binding row and the single-source sentence.
- `templates/codex/.agents/skills/review/SKILL.md` step 4, `templates/codex/.agents/skills/flow/references/execution-agy.md` "Session defaults and roles", and `templates/agent-workflows/.tarnished/workflows/review.md` step 4.2.
- Copy every edited template over its workspace mirror.
- Done when:
  - `scripts/verify-mirrors.sh` passes;
  - `git grep -nE "passes no .--model|pins neither|Tarnished pins|reviewer CLI's own config|reasoning effort: inherited\)"` matches only frozen records (`docs/design/#336`, `docs/review/`) and the intended fallback description, `(model: <label> (configured) | default, reasoning effort: inherited)` as the absent case;
  - no skill names a model id (the `reviewer_config.bats` guards pass).

### Step 8: Contracts and user documentation (FR-9)

- `AGENTS.md` §3, §4, §6 and §7 per design §D6. The new §4 rule text must read as a reviewer invariant.
- `templates/codex/AGENTS.md` Foundation Maintenance list; the `templates/agy/plugin.sh` header (done in Step 4).
- `docs/setup.md` Antigravity CLI: the intro, the Reviewer paragraph (passing, confirmation, label, changing per branch versus refresh, the API-key caveat, unsetting) and the Verification-status note (only items exercised in Step 10). Prose only, never the model id.
- `docs/maintenance.md`: the ownership table row, the catalog paragraph, and a #339 paragraph in the Antigravity CLI subsection (the `2942806` hash, behaviour before `--refresh`, committing the file).
- Done when:
  - `git grep -n "No Gemini model ID\|its only agent-owned destination\|no repository-level .agy. settings"` matches only frozen records;
  - the `reviewer_config.bats` guards pass, so the documentation names no Gemini id;
  - `AGENTS.md` §7 and `scripts/verify-mirrors.sh` list the same pairs.

### Step 9: Full verification

- `scripts/verify-mirrors.sh`; `npx bats tests/`; `bash -n` on every touched script; shellcheck on `review-agy.sh`, `plugin.sh`, `agents.sh`, `refresh-assets.sh` and `common.sh`; `cargo test` is unaffected but run as CI does.
- Re-check the FR-8 invariants: both updater copies are identical, the definition blocks are identical (`agent_definition.bats`), `refresh-legacy.json` has six entries ending with `2942806…`, and the fixture hash matches.
- Done when every command above succeeds and the PR lists the commands and their results.

### Step 10: Runtime validation of both reviewers (acceptance criteria)

Run in this container, with `codex` and a signed-in `agy`. Record each command, its exit status and the relevant output lines in the PR description.

1. **Codex config acceptance**: `echo "Reply with OK." | codex exec - --sandbox read-only --strict-config` from the branch worktree, so the bumped `.codex/config.toml` supplies the values. Done when it exits 0 and answers.
2. **Codex explicit values (the `/review` path)**: `echo "Reply with OK." | codex exec - --sandbox read-only --strict-config -c model="gpt-6.3-astra" -c model_reasoning_effort="high"`. Done when it exits 0 and answers.
3. **agy, shipped configuration.**
   - Record `sha256sum ~/.gemini/antigravity-cli/settings.json`, or its absence.
   - Run `bash .claude/scripts/review-agy.sh --worktree <branch worktree> --prompt-file <tmp prompt asking for a one-line review ending in "**Overall**: COMMENT"> --meta-file <tmp>/meta.json`.
   - Done when it exits 0 and the meta file has `model == "gemini-4-neon-high"`, `effort == "high"`, `config == "valid"`, `model_confirmed == true` and `status == "SUCCESS"`. `model_confirmed` implies that `init.model` matched. The settings hash must be unchanged.
4. **agy, configuration removed.** Use a scratch git repository with one commit and no `.tarnished/review-agy.json`. Done when the same command exits 0 and the meta file has `config == "absent"`, `effort == "inherited"`, `model` equal to `default` or `<label> (configured)`, and `model_confirmed == false`. The before/after behaviour is unchanged.
5. **agy, invalid and rejected values.** In scratch repositories:
   - `{"model": "-x"}` must exit 4 with `CONFIG_INVALID`, and no headless `agy` run may start (only the probe's `agy models` runs). Check by timing: it returns within the probe time.
   - `{"model": "no-such-model-xyz"}` must exit 4, with `agy`'s "invalid model selection" error and the hint.
   - Neither prints a review on stdout.
6. Update the `docs/setup.md` Verification-status rows that these runs exercise:
   - M2: signed-in half only;
   - M3: a one-line stream-json prompt yields one `SUCCESS` and exit 0.

   Leave the others `unverified`.

- Done when items 1–5 meet their criteria and the PR records them. If any fails, it is a blocker for `/pr`, not a documentation note.

## Test Strategy

| Layer | Where | What |
| --- | --- | --- |
| Static guards | `tests/reviewer_config.bats` | Codex pin and parity; no `gpt-6-astra`; Gemini ids only in the two `review-agy.json` files; GPT ids only in the `config.toml` pair; the shipped `agy` file valid |
| Runner unit | `tests/review_agy.bats` (mock `agy`) | absent, unreadable, valid and invalid configurations; argv content and forbidden flags; `init.model` confirmation and mismatch; rejection; worktree versus cwd; linked worktree; `~/.gemini` untouched; no false change detection |
| Distribution | `tests/agent_definition.bats`, `tests/plugin_agy.bats`, `tests/plugin_tracking.bats`, `tests/plugin_idempotency.bats` | definition parity; derived row; scaffold install; not ignored; not manifest-tracked; absent without `agy` |
| Refresh / migration | `tests/refresh_assets.bats`, `tests/setup_upgrade.bats` | gating, backup and replace, B1, workspace shape, the pre-#339 updater fixture and hash, `--refresh` / root `--upgrade` replacement |
| Mirrors | `scripts/verify-mirrors.sh` (CI) | all pairs, including the new one |
| Runtime | Step 10 (manual, recorded in the PR) | both reviewers against the real backends |

## Risks

| Risk | Mitigation |
| --- | --- |
| `agy` renames or retires `gemini-4-neon-high` | Exit 4 with `agy`'s error and the hint. The fix is a one-line edit of the single declaration site, followed by Step 10.3 |
| The API-key path rejects the Gemini id (research A10) | Exit 4, never a silent fallback. `docs/setup.md` says to set `model` to `null` |
| A mirror missed among the many restatements | `verify-mirrors.sh` in CI; the Step 7 and Step 8 greps; the `reviewer_config.bats` guards |
| The updater changed without migration | Step 3 fixes the order (fixture before edit) and Step 9 re-checks it |
