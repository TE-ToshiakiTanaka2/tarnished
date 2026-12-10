# Review: #335 Generalize agent selection: independent primary/reviewer and vendor-neutral .agents assets

```yaml
repository: TE-ToshiakiTanaka2/tarnished
issue_number: 335
review_status: complete
reviewed_head: 34d2e480d422fc10ee75c7d1704091bf2e659367
verified_head: 071986d5cc94315319ca729c95b462684b10027f
base_ref: develop
base_commit: c0dd635ab9f81935b941381cee9aeb2772219a2f
merge_base: c0dd635ab9f81935b941381cee9aeb2772219a2f
issue_body_sha256: 7dd1704cab92aaf2b3b91e6466f6b9f28bde253a8554b8f64fa6a8338c43af9c
```

- **Branch**: `feature/TE-ToshiakiTanaka2/#335/generalize-agent-selection-independent-primary`
- **Target**: `develop` (fetched `c0dd635ab9f81935b941381cee9aeb2772219a2f`); merge base is the same commit
- **Reviewed head**: `34d2e480d422fc10ee75c7d1704091bf2e659367` (design commit `a289e71` + ten implementation commits `f3184bf`..`34d2e48`); working tree and index clean at review time, so the committed diff is the whole change
- **Scope**: Large — 58 files, +5071/-417 including the design commit; implementation alone 48 files, +3570/-350. All nine criteria applied, plus architecture adherence to the design
- **Timestamp**: 2026-12-10T02:10:11Z
- **Reviewer**: Codex CLI (model: gpt-6-astra, reasoning effort: high). `codex-cli 0.175.0`, `codex exec - -C <worktree> --sandbox read-only --strict-config -c model=… -c model_reasoning_effort=…`. Model and effort are the values in the worktree's `.codex/config.toml`, passed explicitly; a minimal runtime check with the same flags answered before the review ran. Resolution ladder: no explicit flag; `.tarnished/agent-profile.json` carries unrendered `{{…}}` placeholders, so there is no configured reviewer; rung 3 selected the first available external reviewer CLI that is not the active session's agent (`command -v codex`)
- **Ground truths supplied**: `docs/design/#335/design.md` and `api-spec.md` in full; issue #335 Requirements section (digest above)

## Review input and its limits

The prompt inlined the branch diff with three kinds of content left out, each stated to the reviewer:

- Workspace mirrors that are byte-identical to template files in the diff (`.agents/**`, `.claude/skills/**`, `.tarnished/**`, `.devcontainer/scripts/refresh-assets.sh`). `scripts/verify-mirrors.sh` reported every pair identical at the reviewed head, so the template side that was inlined is the same content.
- `tests/fixtures/refresh-assets.pre-335.sh`, byte-identical to the base commit's `templates/core/.devcontainer/scripts/refresh-assets.sh` (`cmp` at review time).
- `docs/design/**`. The per-issue design and API spec were supplied as the Design Reference; the regenerated shared snapshot under `docs/design/shared/` was **not** in the prompt.

The reviewer reported that its sandbox could not start a shell, so it could not open files in the worktree or run tests and mirror checks. Its review therefore covers the inlined diff and references only. Consequences: `docs/design/shared/*` (documentation) was not independently reviewed, and the test and mirror results in this record are the orchestrator's, not the reviewer's.

## Review Output (verbatim)

### Critical (must fix)

None.

### Major (must fix before PR)

- [refresh-assets.sh:385](/workspace/templates/core/.devcontainer/scripts/refresh-assets.sh:385) **Malformed identifier fields discard valid capability evidence.** `load_agent_evidence` stores `PROFILE_OPTIONS` only when every identifier field passes validation. A profile such as `{"ai_profile":"codex-main","installed_agents":"codex"}` therefore loses its valid legacy selection. Without manifest or filesystem evidence, refresh skips both Codex settings and shared skills instead of restoring them. The previous updater enabled Codex from this profile.

  Preserve the parsed object for field-by-field capability checks, and emit validation warnings separately. Add regression cases combining malformed fields with valid `codex-main`/`dual` or identifier evidence, without fallback evidence. Apply the fix to both updater mirrors.

### Minor (fix when cheap)

None.

### Suggestions (nice to have)

None.

### Positive

- Centralized selection resolution and explicit dual-profile round trips substantially reduce inconsistent interpretation.
- Keeping shared asset source paths unchanged protects existing refresh ownership.
- Definition parity checks, legacy updater fixtures, and scaffold equivalence tests provide useful compatibility coverage.

Verification was limited to the supplied diff and references. Shell inspection failed because the sandbox could not start; the escalation request also failed. Tests and mirror checks could not be independently run.

**Final verdict: REQUEST_CHANGES.**
## Orchestrator Triage

| # | Severity | Finding | Verified against the code | Disposition |
| --- | --- | --- | --- | --- |
| 1 | Major | `refresh-assets.sh :: load_agent_evidence` kept the parsed profile only when every identifier field type-checked, so a profile with a valid legacy `ai_profile` and one malformed identifier field lost its Codex evidence | Confirmed. With `{"ai_profile":"codex-main","installed_agents":"codex"}` and no manifest or on-disk evidence, `PROFILE_OPTIONS` stayed empty and `legacy_codex_evidence` could not see `codex-main`; the pre-#335 updater validated `ai_profile` only and enabled Codex. This contradicts design §Data Flow 5 (evidence is a union that never subtracts) | Must fix — fixed in `071986d` |

No Critical, Minor, or Suggestion findings were reported. Nothing was deferred.

## Fixes Applied

- `071986d` `fix: address review feedback for #335` (applied by the `executor`):
  - The profile is kept whenever it is a JSON object whose `ai_profile` is a legacy value, as before #335. Identifier-field type checks no longer decide whether it is kept; they only trigger the existing warning, once per run.
  - Evidence is evaluated field by field: `codex-main`/`dual` count from the kept profile, and a well-formed identifier field counts even when a sibling identifier field is malformed.
  - `PROFILE_HAS_IDS` is true only when at least one identifier key is present and every present one is well-formed and rendered. A malformed field leaves the profile in its pre-#335 reading, so the `.agents/skills`-presence rule is kept rather than lost.
  - Applied byte-identically to `templates/core/.devcontainer/scripts/refresh-assets.sh` and `.devcontainer/scripts/refresh-assets.sh`. No `exit` path added.
  - Regression tests in `tests/refresh_assets.bats`, each with the profile as the only evidence: malformed field with `codex-main`, with `dual`, with a well-formed sibling id naming Codex; controls for a malformed field naming no agent, a non-object profile, and an unknown `ai_profile`; and the `.agents/skills` legacy rule with and without well-formed ids.
- The executor reported that the manifest side has no all-or-nothing gate (`scaffold_options` is read without a type filter and each key is checked on its own) and that no other such pattern exists in the gating code.

## Orchestrator Verification

Checks run by the orchestrator, not by the reviewer (whose sandbox could not start a shell):

| Check | Head | Result |
| --- | --- | --- |
| `npx --yes bats -j 1 tests/` | `34d2e48` | 603 tests, 602 passed. The one failure, `common_mise.bats` "mise_toml_ensure inserts a dotted key beside top-level dotted siblings", needs `python3`, which this container lacks; it fails identically on the base commit (executor's baseline: 545 tests, 544 passed) |
| `npx --yes bats tests/refresh_assets.bats tests/agent_definition.bats` | `071986d` | 93 tests, 93 passed, including the three new `#335 malformed identifier field` cases |
| `bash scripts/verify-mirrors.sh` | `071986d` | all mirror pairs byte-identical |
| Fix diff read against the finding | `071986d` | resolves the finding; `tests/fixtures/refresh-assets.pre-335.sh`, `scripts/lib/refresh-legacy.json` and the agent-definition block are unchanged from `34d2e48` |

Reported by the executor and not re-run by the orchestrator: the four-suite run at `071986d` (`refresh_assets`, `agent_definition`, `setup_maintenance`, `setup_upgrade`: 165 of 165), shellcheck on both updater copies (only the four pre-existing SC2015 notes each), and the one-off base-commit scaffold comparison for the six legacy invocations (every difference inside the design's allow-list).

Only the updater and its tests changed between `reviewed_head` and `verified_head`, and the change is the fix for the single finding, so the review was not repeated on the fix commit.
