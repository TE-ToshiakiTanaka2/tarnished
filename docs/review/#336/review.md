# Review: #336 Add Antigravity CLI (agy) flavor as primary agent and external reviewer

```yaml
repository: TE-ToshiakiTanaka2/tarnished
issue_number: 336
review_status: complete
reviewed_head: c9fe35aabd7b2f280ea0bd8f32c6a9723445d6e2
verified_head: 138292e05b41f6edcde62f6442d44d66f29a8157
base_ref: develop
base_commit: 091017ec1220d89c31b22b34c97551577d2879e1
merge_base: 091017ec1220d89c31b22b34c97551577d2879e1
issue_body_sha256: 7d8678130b85a980529a0cf8ad2565a8931ba82e2bab92f81320842f81b7f33f
```

- **Branch**: `feature/TE-ToshiakiTanaka2/#336/add-antigravity-cli-agy-flavor-as-primary-agent`
- **Target**: `develop` (fetched `091017ec1220d89c31b22b34c97551577d2879e1`); merge base is the same commit
- **Reviewed head**: `c9fe35aabd7b2f280ea0bd8f32c6a9723445d6e2` (design commit `77b09b6` + six implementation commits `fa367aa`..`c9fe35a`); working tree and index clean at review time
- **Scope**: Large — 53 files, +5042/-125 including the design commit; implementation alone 42 files, +3636/-77. All nine criteria applied, plus architecture adherence to the design
- **Timestamp**: 2026-12-10T05:38:23Z
- **Reviewer**: Codex CLI (model: gpt-6-astra, reasoning effort: high). `codex-cli 0.175.0`, `codex exec - -C <worktree> --sandbox read-only --strict-config -c model=… -c model_reasoning_effort=…`. Model and effort are the values in the worktree's `.codex/config.toml`, passed explicitly; a minimal runtime check with the same flags answered before the review ran. Resolution ladder: no explicit flag; `.tarnished/agent-profile.json` carries unrendered `{{…}}` placeholders, so there is no configured reviewer; rung 3 selected the first available external reviewer CLI in table order that is not the active session's agent (`codex`). The new `agy` row was not eligible: `agy` is not installed in this container and no Google credentials exist
- **Ground truths supplied**: `docs/design/#336/design.md`, `api-spec.md` and `research.md` in full; issue #336 Requirements section (digest above, including the FR-8 amendment made during design)

## Review input and its limits

The prompt inlined the implementation diff (commits after the design commit) with three kinds of content left out, each stated to the reviewer:

- Workspace mirrors byte-identical to template files in the diff (`.agents/**`, `.claude/**`, `.devcontainer/scripts/refresh-assets.sh`, `.devcontainer/scripts/setup_agy.sh`). `scripts/verify-mirrors.sh` reported every pair identical at the reviewed head.
- `tests/fixtures/refresh-assets.pre-336.sh`, byte-identical to the base commit's `templates/core/.devcontainer/scripts/refresh-assets.sh` (`cmp`).
- `docs/design/**`. The per-issue design, API spec and research were supplied as the Design Reference; the regenerated shared snapshot under `docs/design/shared/` was **not** in the prompt and was not independently reviewed.

As in the #335 review, Codex's shell sandbox cannot start in this container, so the reviewer was told to assume it could not open files; it stated that this was a static review of the supplied diff, that it executed no tests, and that it accepted mirror parity as supplied evidence. The test and mirror results in this record are the orchestrator's.

No one in this run — author, orchestrator or reviewer — observed a signed-in `agy`. The reviewer was told so and asked to check whether the implementation upholds the design's rule that a documented-only fact may only make a review run fail.

## Review Output (verbatim)

### Critical (must fix)

None.

### Major (must fix before PR)

- [review-agy.sh:119](/workspace/templates/claude/.claude/scripts/review-agy.sh:119) **The read-only backstop does not uphold the fail-safe rule.** Pre-create `ignored/cache/f`, then have the mock modify its contents and emit a valid `SUCCESS` review: both fingerprints remain identical and the runner exits 0. Writes outside the worktree, changes to `.git/config`, and prohibited network operations are also unobserved. These cases depend entirely on documented-only permissions working correctly, contradicting D5 and FR-5. Add independently enforced containment, or fail closed when it cannot be established. Extend tests to modify an *existing* ignored file; the current test only creates a new ignored entry.

- [review-agy.sh:343](/workspace/templates/claude/.claude/scripts/review-agy.sh:343) **The verdict predicate accepts responses that explicitly decline to review.** For example, `I could not review this branch. Expected output: Overall: APPROVE, REQUEST_CHANGES or COMMENT.` passes the substring regex. With `SUCCESS` and an unchanged fingerprint, this becomes an accepted review despite containing no verdict line. Require a complete, anchored verdict line with an exact supported value and add negative cases for explanatory prose and verdict-token suffixes.

### Minor (fix when cheap)

- [review-agy.sh:82](/workspace/templates/claude/.claude/scripts/review-agy.sh:82) **Metadata can modify the worktree after its final fingerprint.** The path check resolves only the metadata directory. An external `/tmp/meta.json` symlink pointing to `tracked.txt` passes validation; `write_meta` subsequently follows it, overwrites the tracked file, and still reports `worktree_unchanged: true`. Write metadata atomically outside the worktree without following destination links, and test this case.

- [review-agy.sh:81](/workspace/templates/claude/.claude/scripts/review-agy.sh:81) **Effort is always reported as `default`, even when inherited settings specify another effort.** The supplied research explicitly says `/effort` persists non-default choices, while the runner neither overrides nor resolves that setting. This falls short of FR-5’s requirement to record actual effort or `default` when unset. Obtain verifiable effective configuration, or label the value as unknown/inherited and document the remaining requirement gap.

- [setup_agy.sh:99](/workspace/templates/agy/.devcontainer/scripts/setup_agy.sh:99), [review-agy.sh:105](/workspace/templates/claude/.claude/scripts/review-agy.sh:105) **The installer and probe timeouts lack a forced termination deadline.** Unlike the review invocation, these calls omit `--kill-after`; a process that ignores SIGTERM can keep them waiting indefinitely. Add a kill deadline and test an actual TERM-ignoring process. The installer test’s mocked exit 124 verifies error handling, but does not establish bounded execution.

### Suggestions (nice to have)

None.

### Positive

- Agent registration, derived installation markers, and shared-asset installation follow the existing architecture.
- Keeping the new destination out of the upstream catalog protects projects using older updaters.
- Refresh tests cover user-file preservation, malformed evidence, migration, and Codex compatibility.
- Signed-in verification gaps are documented clearly.

This was a static review of the supplied diff against both references. Tests were not executed; mirror parity was accepted as supplied evidence.

**Final verdict: REQUEST_CHANGES**
## Orchestrator Triage

| # | Severity | Finding | Verified against the code | Disposition |
| --- | --- | --- | --- | --- |
| 1 | Major | The read-only backstop of `review-agy.sh` missed real effects: content changes to already-ignored files, `.git/config`, writes outside the worktree, network operations | Confirmed. The fingerprint hashed tracked and untracked content and only the *set* of ignored entries, so a same-path content change under an ignored directory left both fingerprints equal. The design had accepted this as a limit while also claiming that a documented-only fact can only make a run fail; the two statements contradict each other | **Fixed in part, remainder deferred with rationale.** Inside the reviewed worktree and its git directories: fixed in `d52d239` with an independent ctime scan. Outside them (other paths, network): cannot be observed by the runner; documented as a residual risk — see "Deferred" below |
| 2 | Major | The verdict predicate accepted a response that declines to review but quotes the expected format | Confirmed: the regex was an unanchored substring match | Must fix — fixed in `d52d239` |
| 3 | Minor | `--meta-file` could be a symlink outside the worktree pointing at a tracked file, overwritten after the final fingerprint | Confirmed | Fixed in `d52d239` |
| 4 | Minor | Effort always recorded as `default` although the user's saved `/effort` choice may apply | Confirmed: the runner neither passes nor resolves effort | Fixed in `d52d239` / `d01f77a`: recorded as `inherited` |
| 5 | Minor | Installer and probe `timeout` calls lacked a forced-kill deadline | Confirmed | Fixed in `d52d239` |
| O1 | Minor (orchestrator) | The stream's `init` event reports the effective `permission_mode`; the runner did not check it | Raised during the orchestrator's implementation review, from the headless doc | Fixed in `d52d239`: exactly one `init` event with `permission_mode` `request-review` is required |

No Critical findings and no Suggestions were reported.

### Deferred: effects outside the reviewed worktree (part of finding 1)

The reviewer asked for independently enforced containment, or failing closed when it cannot be established. Neither is adopted for effects outside the worktree and its git directories:

- Independent containment needs an OS-level sandbox. None is reliably available inside a devcontainer; in this very container Codex's own bubblewrap sandbox cannot start.
- Failing closed would mean the `agy` reviewer row can never run, which removes the feature FR-5 asks for.
- The remaining trust is of the same kind the other reviewer rows place in their vendor's mechanism (Codex's sandbox, Claude's tool allowlist). What differs is that `agy`'s permission rules were never observed in a signed-in run here.

So writes to other paths and network access during an `agy` review are prevented only by `agy`'s session deny rules (`write_file(*)`, `command(*)`, `mcp(*)`, `read_url(*)`, `execute_url(*)`, default mode with `request-review`, no non-workspace access). This is stated in the runner's header, both `/review` skill copies, `execution-agy.md`, the repository `AGENTS.md` and `docs/setup.md`, and it is what manual checklist item M7 must establish. Every overclaiming sentence ("proven read-only") was reworded. The container user also has passwordless `sudo`; if the deny rules did not hold, a command run as root could defeat the ctime scan as well. Until M7 is run by someone who can sign in, treat the `agy` reviewer as unverified.

## Fixes Applied

- `d52d239` `fix: address review feedback for #336` and `d01f77a` `fix: address review feedback for #336 (docs)` (applied by the `executor`):
  - **Change scan (finding 1).** A marker file is created outside the scanned trees just before `agy` starts; after the run, any file or directory under the worktree, `--absolute-git-dir` or `--git-common-dir` whose ctime is newer than the marker makes the run exit 5. The git fingerprint is kept. A scan that cannot complete is exit 4. Tests: same-size content change to an existing ignored file with its mtime restored, a `git config` write, deletion and chmod of an ignored file, a write to a linked worktree's shared `info/exclude`; no-op runs on a repository with ignored content and on a linked worktree exit 0.
  - **Verdict line (finding 2).** A response passes only when one whole line is `Overall: <APPROVE|REQUEST_CHANGES|COMMENT>` apart from Markdown emphasis and whitespace. Negative tests include the reviewer's prose example, `APPROVED`, two values, and the three values on one line.
  - **Metadata (finding 3).** A symlinked or non-regular `--meta-file` is a usage error; metadata is written to a temporary file and renamed into place; the change scan runs after the metadata write.
  - **Effort (finding 4).** Recorded as `inherited`; reviewer table, artifact label and docs updated.
  - **Deadlines (finding 5).** `--kill-after` on the probe and the installer; 137 handled like 124; tests with TERM-ignoring mocks.
  - **Init check (O1).** Missing, repeated, mode-less or wrong-mode `init` events are exit 4.
- `6d91678` `docs: align #336 design with the reviewed implementation` (authored by the `designer`, committed by the orchestrator): the design's fail-safe rule, read-only layer table, success predicate and effort label now describe the as-built behaviour.

The executor reported that every new negative test for findings 1, 2, 3 and O1 fails against the pre-fix runner at `c9fe35a` (not re-run by the orchestrator).

## Orchestrator Verification

Checks run by the orchestrator, not by the reviewer:

| Check | Head | Result |
| --- | --- | --- |
| `npx --yes bats -j 1 tests/` | `c9fe35a` | 673 tests, 672 passed. The one failure, `common_mise.bats` "mise_toml_ensure inserts a dotted key beside top-level dotted siblings", needs `python3`, which this container lacks, and fails identically on `develop` |
| `npx --yes bats tests/review_agy.bats tests/setup_agy.bats tests/plugin_agy.bats tests/agent_definition.bats` | `d01f77a` | 62 tests, 62 passed |
| `bash scripts/verify-mirrors.sh` | `d01f77a` | all mirror pairs byte-identical |
| Fix diff read against each finding | `d01f77a` | resolves findings 2-5 and O1, and finding 1 within the worktree and git directories; the updater, `scripts/lib`, `setup.sh` and the fixtures are unchanged since `c9fe35a` |

Reported by the executor and not re-run by the orchestrator: the full suite at `d01f77a` (682 tests, 681 passed, same single failure) and shellcheck on the changed scripts (clean).

Not verified by anyone: any signed-in `agy` behaviour (checklist M1-M12 in `docs/setup.md`). The fixes are confined to the reviewer runner, the installer helper's deadline, their tests and documentation wording, and each was checked against its finding, so the review was not repeated on the fix commits.

`verified_head` is `6d91678`, the documentation-only commit that aligns the design with the fixes; the last code change is `d01f77a`.

### After the PR quality pass

`138292e` `refactor: update stale optional-agent comments in setup.sh (#336)` changed two comments in `setup.sh` (three lines, no code). The orchestrator read the diff and moved `verified_head` to it; the executor ran `agent_selection.bats`, `plugin_agy.bats` and `setup_upgrade.bats` at that commit (100 of 100) and `verify-mirrors.sh` (identical).
