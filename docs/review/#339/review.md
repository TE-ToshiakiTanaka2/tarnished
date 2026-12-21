# Review: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

```yaml
repository: TE-ToshiakiTanaka2/tarnished
issue_number: 339
review_status: complete
reviewed_head: aa77d06c19af660ceb28514daf3d2dd490d3f80a
verified_head: 6fe61d736e9a9e4756ae236c437a432394ccbe3d
base_ref: develop
base_commit: 29428068a75e32be6738376d9ba369086b79f42d
merge_base: 29428068a75e32be6738376d9ba369086b79f42d
issue_body_sha256: a789029e000da2dbcbf3b095d62f3083808fe839dbb209dd0dbd3974a17096f7
```

- **Branch**: `feature/TE-ToshiakiTanaka2/#339/rebind-external-reviewers-codex-to-gpt-6-3-astra`
- **Target**: `develop` (fetched `29428068a75e32be6738376d9ba369086b79f42d`); merge base is the same commit
- **Reviewed head**: `aa77d06c19af660ceb28514daf3d2dd490d3f80a` (design commit `8a8fa3b` + nine implementation commits `7a86379`..`aa77d06`); working tree and index clean before and after the review run
- **Scope**: Large — 45 files, +2720/-117 including the design commit and the 894-line updater fixture. All nine criteria applied, plus architecture adherence to the design
- **Timestamp**: 2026-12-21T02:30:12Z
- **Reviewer**: Codex CLI (model: gpt-6.3-astra, reasoning effort: high). `codex-cli 0.179.0`, `codex exec - -C <worktree> --sandbox read-only --strict-config -c model=… -c model_reasoning_effort=…`. Model and effort are the values in the worktree's `.codex/config.toml` (the values this branch introduces), passed explicitly; the run's own header reported `model: gpt-6.3-astra`, `reasoning effort: high`, `sandbox: read-only`, and minimal runtime checks with the same flags answered before the review ran. Resolution ladder: no explicit flag; `.tarnished/agent-profile.json` carries unrendered `{{…}}` placeholders, so there is no configured reviewer; rung 3 selected the first available external reviewer CLI in table order that is not the active session's agent (`codex`, `command -v codex`, logged in). Not a fallback review
- **Ground truths supplied**: `docs/design/#339/design.md` in full; the complete body of issue #339 (digest above)

## Review input and its limits

The prompt inlined `git diff <merge base> <reviewed head>` with two exclusions, each stated to the reviewer as being in the worktree and in scope:

- `tests/fixtures/refresh-assets.pre-339.sh`, a verbatim copy of the base commit's `templates/core/.devcontainer/scripts/refresh-assets.sh` (sha256 `2b1d7f10…3fc6`, confirmed by the orchestrator against `git show 2942806:…`).
- `docs/design/#339/*`; `design.md` was supplied as the Design Reference. The regenerated shared snapshot under `docs/design/shared/` **was** in the diff.

The reviewer reported that its local sandbox could not start, so it could not execute `scripts/verify-mirrors.sh`, bats, ShellCheck or live reviewer checks; its review is static, against the supplied diff, the design, the issue and the merge-base source. The test, mirror and runtime results recorded below are the orchestrator's and the executor's.

## Review Output (verbatim)

### Critical (must fix)

No findings.

### Major (must fix before PR)

- **[`.claude/scripts/review-agy.sh:611–612`](.claude/scripts/review-agy.sh#L611)** — Model confirmation can accept a mismatched `init.model`. Bash command substitution strips trailing newlines and discards embedded NUL bytes. Consequently, an emitted JSON model of `"m-1\n"` can satisfy a request for `"m-1"` and produce `model_confirmed: true`. This violates FR-3 and FR-4. Compare the values directly inside jq using `jq -e --arg model "$REVIEW_MODEL" '.init.model == $model'`. Add regression cases for escaped trailing newlines and embedded NULs. Update the template mirror together.

- **[`templates/core/.devcontainer/scripts/refresh-assets.sh:501–515`](templates/core/.devcontainer/scripts/refresh-assets.sh#L501)** — Capability gating can be bypassed by a broad custom mapping. `row_gated_off` checks the mapping destination, while `reconcile_mapping` enumerates individual files beneath it. A custom `.tarnished → .tarnished` mapping therefore includes the newly shipped workspace `review-agy.json` even in a Claude-only project. An existing developer-owned copy can be backed up and replaced despite the FR-7/NFR-3 guarantee. Apply capability gating to each candidate destination before reconciliation, including prior-state candidates. Add a regression test covering a broad mapping with `agy` disabled and an existing developer-authored file.

### Minor (fix when cheap)

- **[`.claude/scripts/review-agy.sh:368–369`](.claude/scripts/review-agy.sh#L368)** — The absence check precedes validation of the `.tarnished` parent. A dangling parent symlink, or one pointing to a directory without `review-agy.json`, returns `absent` and permits a default-model review. Design §D4 explicitly classifies a symlinked parent as invalid. Check the parent symlink first and extend the existing symlink test.

- **[`.claude/skills/_shared/delegation/SKILL.md:45`](.claude/skills/_shared/delegation/SKILL.md#L45)** and **[`.agents/skills/flow/references/execution.md:30`](.agents/skills/flow/references/execution.md#L30)** — Both retain the old statement that the external reviewer uses its own CLI configuration. The new Antigravity configuration is Tarnished-owned and interpreted by the runner. FR-9 requires updating every statement of the old rule. Point both passages to the reviewer table and update their template mirrors.

- **[`.claude/skills/review/SKILL.md:80`](.claude/skills/review/SKILL.md#L80)** — The instruction to record `default` for *any* unset or unreadable value contradicts the Antigravity table and Phase 3D, which require `inherited` for unset effort and allow a saved model label. Scope that instruction explicitly to Codex and require Antigravity labels to use the runner metadata.

### Suggestions (nice to have)

- **[`tests/reviewer_config.bats:16–19`](tests/reviewer_config.bats#L16)** — `_tracked_matches` suppresses every `git grep` failure with `|| true`. Distinguish exit 1 (no matches) from execution errors, and assert that each model-ID search returns its expected pair of files. This would prevent a failed repository scan from silently weakening the single-source guards.

### Positive

- The runner validates configuration values before constructing an argument array, with appropriate protection against option injection.
- Worktree-specific resolution, linked-worktree coverage and separate handling of unset values follow the design closely.
- The implementation preserves session-only permission settings and the existing change-detection sequence.
- The migration registry retains earlier entries. I independently calculated the merge-base updater’s SHA-256 and confirmed that it matches the new `2942806` registry entry.
- The additional tests cover a substantial range of invalid configurations, backup behavior, migration and reviewer attribution.

### Verification limitations

I reviewed the supplied implementation diff against the design, issue requirements and accessible merge-base source. The local sandbox could not start, and approval requests to run the mirror check failed. GitHub exposed the merge base but did not resolve the reviewed head.

Consequently, I could not independently execute `scripts/verify-mirrors.sh`, Bats, ShellCheck, live reviewer checks or CI, or compare the new fixture directly against the original updater. The runtime evidence described in the documentation remains independently unverified.

No files were modified.

**Overall**: REQUEST_CHANGES
## Orchestrator Triage

Every finding was checked against the code before it was accepted. All were confirmed and all were sent to the `executor`; nothing was deferred.

| # | Severity | Finding | Verified? | Disposition |
| --- | --- | --- | --- | --- |
| 1 | Major | `init.model` comparison goes through command substitution, which strips trailing newlines and NULs, so a mismatched value can be confirmed | Confirmed by reading `review-agy.sh` (`init_model="$(jq -r …)"`) | Fix |
| 2 | Major | Capability gating is row-level only; a broad custom mapping (`.tarnished → .tarnished`) reconciles an agent-owned file for a disabled agent | Confirmed: `row_gated_off` tests only whether the row's `dst` lies under a destination, and `reconcile_mapping` enumerates files beneath a directory mapping. The gap predates this branch (`.agents/mcp_config.json`, `.codex/config.toml` since #335/#336); this branch adds a file to it, so it is fixed here for every agent and shared destination | Fix |
| 3 | Minor | The absence check runs before the `.tarnished` parent symlink check | Confirmed; design §D4 classifies a symlinked parent as invalid | Fix |
| 4 | Minor | Two surviving statements of the old rule (`_shared/delegation/SKILL.md`, `flow/references/execution.md`) | Confirmed by grep | Fix |
| 5 | Minor | `/review` Phase 2 "record `default` for any unset value" contradicts the Antigravity row | Confirmed | Fix |
| 6 | Suggestion | `_tracked_matches` swallows every `git grep` failure | Confirmed; cheap | Fix |

## Fixes Applied

Applied by the `executor` subagent (delegated), in three commits:

| Commit | Findings | Change |
| --- | --- | --- |
| `e1db3b8` | 1, 3 | `review-agy.sh` (template + mirror): the model is compared inside jq (`.init.model == $model`), with a sanitized copy used only for the message; the parent-symlink check precedes the absence check. Tests: trailing-newline and NUL variants of `init.model` → exit 4 / `MODEL_MISMATCH` / `model_confirmed: false`; dangling and empty-target `.tarnished` symlinks → exit 4 / `CONFIG_INVALID` |
| `e16fbf5` | 2 | `refresh-assets.sh` (both copies, byte-identical): the destination test is factored into `path_gated_off`, used by `row_gated_off` and applied to every candidate path in `reconcile_mapping` (including prior-state candidates); a gated path is left entirely alone. The agent-definition block, the legacy registry and the pre-#339 fixture are untouched. Tests: broad `.tarnished` and `.agents` mappings without `agy`, and the enabled/then-disabled case. `AGENTS.md` §6, `docs/maintenance.md` and `docs/design/shared/{api-spec,architecture,class}.md` state the per-path gate |
| `6fe61d7` | 4, 5, 6 | Old-rule wording replaced in the delegation skill and `execution.md` (templates + mirrors); Phase 2 `default` rule scoped to Codex; `_tracked_matches` fails on a `git grep` execution error and the id guards assert exactly their expected pair of files |

## Orchestrator Verification

Verified at `6fe61d736e9a9e4756ae236c437a432394ccbe3d` by reading each fix commit against the finding it claims to resolve:

- **1**: the equality is evaluated by jq on the single `init` event (the exactly-one-init check runs first), so no shell stripping is involved. Confirmed.
- **2**: `path_gated_off` is the former body of `row_gated_off` with the path as its argument; the per-candidate `continue` sits before `reconcile_file`, so a gated path is neither reconciled, backed up nor removed, and its state entry is not touched. Behaviour for enabled agents and non-destination paths is unchanged (the 117 pre-existing refresh/definition tests pass). Confirmed.
- **3 – 6**: confirmed in the diff.

Checks run by the orchestrator at this head:

- `scripts/verify-mirrors.sh`: all mirror pairs byte-identical.
- `cmp` of the two `refresh-assets.sh` copies: identical; `tests/fixtures/` and `scripts/lib/refresh-legacy.json` unchanged by the fix commits; fixture sha256 equals the registry entry for `2942806`.
- `npx bats tests/reviewer_config.bats tests/review_agy.bats tests/agent_definition.bats tests/refresh_assets.bats`: 162 tests, 160 pass. The 2 failures are the `review_agy.bats` probe tests "no binary anywhere…" and "a binary only in ~/.local/bin…", which fail on the base commit too because a real `agy` is on this container's PATH.

Checks reported by the executor at this head: full `npx bats tests/` — 712 tests, 709 ok, the 3 failures being those two probe tests and `common_mise.bats` "mise_toml_ensure inserts a dotted key…" (no `python3` in the container), all failing on the base commit as well; `bash -n` clean; ShellCheck reports nothing new on changed lines; one real `agy` run through the runner with the shipped configuration → exit 0, meta `model: gemini-4-neon-high`, `effort: high`, `config: valid`, `model_confirmed: true`, `status: SUCCESS`, `worktree_unchanged: true`.

The reviewer's verdict stands as issued (REQUEST_CHANGES at `aa77d06`); the fixes were verified by the orchestrator, not re-reviewed by the external reviewer. No Critical or Major finding remains open and nothing was deferred.
