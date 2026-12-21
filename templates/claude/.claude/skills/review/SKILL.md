---
name: review
description: Independent code review of the current branch before PR creation. Resolves a reviewer from the reviewer table in priority order — explicit flag, configured review agent, any available external reviewer CLI, Claude-native fresh-context subagent — then saves the review artifact and applies fixes.
argument-hint: "[target_branch] [--codex|--agy|--claude|--builtin]"
disable-model-invocation: true
---

# Skill: Review

Independent review of the current branch's implementation before PR creation. Review scope scales with development size. The reviewer is resolved through a fallback ladder, so the skill works with or without an external review agent installed.

This skill is the Claude Code projection of `.tarnished/workflows/review.md`. Keep the shared workflow source and this tool-specific entrypoint aligned.

**This file is the canonical source for the review criteria and the severity taxonomy.** They live inline in the Review Prompt Template below, at the point where the reviewer's prompt is constructed, because every reviewer receives them inline: `codex exec` gets a piped prompt inside a read-only sandbox, `agy` gets it as its single stream-json message under session-only deny rules, and the CI reviewer gets them embedded in workflow YAML. Other documents reference this file rather than restating it.

## Usage

```
/review                    # auto-resolve reviewer, diff against develop
/review main               # diff against main instead
/review --codex            # force Codex CLI reviewer
/review --agy              # force Antigravity CLI reviewer
/review --claude           # force Claude-native subagent reviewer
/review --builtin          # force Codex built-in `codex review`
```

## Roles

Read `.claude/skills/_shared/delegation/SKILL.md` for the role vocabulary and stage ownership; where the two disagree with `.tarnished/workflows/review.md`, the skills are authoritative.

The review itself is the `external-reviewer`'s. Independence is the point: the reviewer must not have seen the reasoning that produced the diff. The **orchestrator** triages the findings, and the **executor** applies the fixes — triage is a judgment about what matters, application is work with an objective success condition.

Where the primary agent has no subagent mechanism, the orchestrator applies the fixes inline; record in the report that delegation was unavailable.

## MCP Tools

Use the following MCP tools for code understanding during review:

- **serena**: `find_symbol`, `get_symbols_overview`, `search_for_pattern` — for tracing code paths and understanding symbol relationships in the reviewed changes

If a listed MCP server is unavailable in the current environment, fall back to the agent's built-in code search and file reading tools — do not stop or ask for installation.

## What This Skill Does

### Phase 1: Collect Context

Read `references/completion.md` relative to this skill for review evidence and reuse rules. Apply all nine criteria at every change size; size changes inspection depth, not which requirements are checked.

1. **Identify branches** — Parse reviewer flags separately from the optional target branch (default `develop`); reject unknown or conflicting flags. For example, `/review --codex` uses `develop`, not `--codex`, as its target. Resolve the issue worktree as `ISSUE_WORKTREE` and the requested target as `TARGET_BRANCH`; fetch its remote ref and bind `BASE_COMMIT` to that fetched commit, `REVIEWED_HEAD` to the issue branch's full commit SHA, and `MERGE_BASE` to `git -C "$ISSUE_WORKTREE" merge-base "$BASE_COMMIT" "$REVIEWED_HEAD"`. These are the inputs used in Phase 3. Record the target commit and reviewed head. Inspect index/working-tree changes and state explicitly what the committed diff excludes; do not silently include unrelated edits or call excluded work reviewed.
2. **Determine issue number** — Extract from branch name (e.g., `feature/user/#123/desc` → `123`)
3. **Load both ground truths** — the design and the issue:
   - `docs/design/#<issue_number>/design.md` and `api-spec.md` if available: architecture decisions, constraints, expected behavior
   - The issue's Requirements section via `gh issue view <issue_number>`. Without it the reviewer treats the design as ground truth, so a requirement dropped upstream of the design passes every check: the code matches the design, and the design matches the reduced issue
4. **Determine review scope** — Based on change size:
   - **Small** (< 100 lines changed): Focused review — all nine criteria, tracing the affected paths
   - **Medium** (100–500 lines): Standard review — all criteria
   - **Large** (500+ lines): Deep review — all criteria + architecture adherence to design

### Phase 2: Resolve the Reviewer

Every reviewer is a row of the reviewer table below. Adding a reviewer CLI means adding a row (and its `.agents` invocation note), not a new rung. Each `Id` is an agent id from Tarnished's agent definition, which is also the reviewer's CLI command name.

| Id | Display | Flags | Kind | Availability | Invocation | Model / effort source | Artifact label | When unavailable |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `codex` | Codex CLI | `--codex` (exec); `--builtin` (built-in review; opt-in only, never automatic) | external CLI | `command -v codex` | exec: Phase 3A. builtin: Phase 3B | `ISSUE_WORKTREE/.codex/config.toml :: model`, `:: model_reasoning_effort`; `default` when unset or unreadable | `Codex CLI (model: <resolved model>, reasoning effort: <resolved effort>)` | Stop with `npm install -g @openai/codex`; unauthenticated → `codex login`, or the Claude-native reviewer with user consent |
| `agy` | Antigravity CLI | `--agy` | external CLI | `bash .claude/scripts/review-agy.sh --probe` exits 0 (binary present **and** signed in or `GEMINI_API_KEY` set) | Phase 3D | `ISSUE_WORKTREE/.tarnished/review-agy.json :: model`, `:: effort`, read and validated by the runner and reported in its meta file; an absent file or unset value falls back to `~/.gemini/antigravity-cli/settings.json :: model` as `<label> (configured)`, else `default`, with effort `inherited` | `Antigravity CLI (model: <meta model>, reasoning effort: <meta effort>)` | Not installed: `curl -fsSL https://antigravity.google/cli/install.sh \| bash`, or rebuild with `--agy`. Not signed in: run `agy` once and sign in, or export `GEMINI_API_KEY`. Runner missing: `.claude/scripts/review-agy.sh` not found; run `./setup.sh --refresh` |
| `claude` | Claude Code | `--claude` | native | Only when the current session is Claude Code (never from another agent's session) | `code-reviewer` subagent: Phase 3C | Session model and effort (`code-reviewer` has no pin) | `Claude Code code-reviewer (model: <session model>, reasoning effort: <session effort>)`, suffixed `— fallback review` when reached by rung 4 | — |

Resolve in priority order (stop at the first match). "The active session's agent" is the agent running this skill — `claude` here.

1. **Explicit flag** — Use the row that declares the flag. If an external row's availability check fails, stop with that row's unavailable hint. `--codex` / `--builtin` select the `codex` row (exec / built-in mode); `--agy` selects the `agy` row; `--claude` selects the `claude` row.
2. **Configured reviewer** — Read `.tarnished/agent-profile.json` and resolve `roles.external-reviewer.agent` (when the `roles` key or the role is absent, use `"review"`):
   - `"review"` resolves to `review_agent_id`. When that is absent or an unrendered `{{...}}` value (a profile written before identifier keys existed), resolve the legacy `review_agent` display string instead: `Codex CLI` → `codex`, `Claude Code` → `claude`, `Manual review` / `Cross-agent review` / unrendered / anything else → no configured reviewer.
   - A concrete id is used directly; `none` means no configured reviewer.

   Use the configured reviewer when it has a row, it differs from the primary agent, and its availability check passes in this session. Resolve the primary agent with the role rule in `.tarnished/workflows/README.md` ("Which role you hold"): in a `dual` profile it is the active session's agent; otherwise `primary_agent_id`, else the legacy `primary_agent` display string. Skip this rung if the profile is missing or unreadable.
3. **Any available external reviewer** — The first `external CLI` row in table order whose id is not the active session's agent and whose availability check passes. From a Claude Code session this is `codex` (Phase 3A), else `agy` (Phase 3D).
4. **Claude-native fallback** — Use the `claude` row's `code-reviewer` subagent (Phase 3C). Mark the artifact as a fallback review.

Then **resolve the reviewer's model and reasoning effort** from the selected row's source column, so they can be recorded in Phase 4. Resolve reviewer configuration and any project-relative profile from `ISSUE_WORKTREE`. For Codex, read `model` and `model_reasoning_effort` from that worktree's `.codex/config.toml` — that file is the single declaration site for both — and record `default` for either value that is unset or unreadable. For Antigravity CLI, do not read the file yourself. The runner reads it from the `--worktree` it is given, validates it, passes the values to `agy`, and reports what it requested and confirmed in the meta file; take both labels from that meta file as written (`model` may be `<label> (configured)` or `default`, `effort` may be `inherited`). A config change must be visible in the artifact rather than silently changing review quality.

`roles.external-reviewer` carries no `model` or `reasoning_effort`: the selected reviewer's configuration file named in its table row is the single declaration site, and a second one could only drift. `roles.external-reviewer.agent` still selects *which* agent reviews.

### Phase 3A: Review via `codex exec` (Codex default)

1. **Collect implementation changes**:
   - `git -C "$ISSUE_WORKTREE" log --oneline "$MERGE_BASE..$REVIEWED_HEAD"` — commits
   - `git -C "$ISSUE_WORKTREE" diff "$MERGE_BASE" "$REVIEWED_HEAD"` — full diff
2. **Construct review prompt** — Use the Review Prompt Template below with diff, commit history, design constraints, and scope-scaled criteria. Inline the criteria; do not replace them with a path reference, since the reviewer runs in a read-only sandbox against a piped prompt.
3. **Execute**, passing the model and effort resolved in Phase 2 explicitly so the artifact attributes the review to settings that were actually used:
   ```bash
   echo "${REVIEW_PROMPT}" | codex exec - -C "$ISSUE_WORKTREE" --sandbox read-only \
     -c model="${REVIEW_MODEL}" -c model_reasoning_effort="${REVIEW_EFFORT}"
   ```
   Omit a `-c` flag whose value resolved to `default`, letting `.codex/config.toml` supply it, and record what the config holds. Use `--strict-config` to catch unknown configuration fields. Verify model and reasoning-effort support with a minimal runtime check as well; schema validation alone does not establish backend availability.
4. **Capture output**

### Phase 3B: Review via `codex review` (with `--builtin`)

1. **Run** `codex review --base "$BASE_COMMIT"` from `ISSUE_WORKTREE`, passing the same resolved `-c model` / `-c model_reasoning_effort` overrides, and capture output. Confirm that worktree's `HEAD` is still `REVIEWED_HEAD` before running; the fetched commit pins the target even when the local `TARGET_BRANCH` has diverged.

This path takes no custom prompt, so it receives **neither** ground truth and applies the reviewer's own built-in criteria rather than the list below — no design reference, and no requirement-adherence check. Record that limitation in the artifact so the review is not read as having covered criteria 8 and 9. It is opt-in via `--builtin` and is never selected automatically for this reason.

### Phase 3C: Review via Claude subagent (fallback or `--claude`)

1. **Launch the `code-reviewer` subagent** (defined in `.claude/agents/code-reviewer.md`) with the Review Prompt Template below as its task. The subagent runs read-only in a fresh context — do not paste your own analysis of the changes into the prompt; let it judge the diff independently.
   - If `.claude/agents/code-reviewer.md` does not exist (e.g. a project scaffolded before it shipped), launch a general-purpose subagent instead with the Review Prompt Template as its task, instructing it to work read-only. The review still runs in a fresh context.
2. **Capture its final message** as the review output.

### Phase 3D: Review via Antigravity CLI (`agy`)

1. **Collect implementation changes** as in Phase 3A.
2. **Construct the review prompt** from the Review Prompt Template, with the criteria inline, and append one line: `State the final verdict on its own line as **Overall**: APPROVE, REQUEST_CHANGES or COMMENT.` The runner rejects a response with no complete verdict line: apart from Markdown emphasis and whitespace, the line is exactly `Overall: <value>` with one value. Write the prompt to a `mktemp` file outside `ISSUE_WORKTREE`; the prompt is sent on stdin, so its size is not limited by the command line.
3. **Execute** the runner from the session's project root — never `ISSUE_WORKTREE/.claude/scripts/`, so a branch under review cannot weaken its own reviewer:
   ```bash
   bash .claude/scripts/review-agy.sh --worktree "$ISSUE_WORKTREE" \
     --prompt-file "$PROMPT_FILE" --meta-file "$META_FILE"
   ```
   The runner probes availability, passes the review policy as session-only `--settings` (deny rules for file writes, commands, MCP tools and web access; never `--dangerously-skip-permissions`), passes `--model` / `--effort` only from `ISSUE_WORKTREE/.tarnished/review-agy.json` (validated; neither when the file is absent or a value unset), requires exactly one `init` event whose `permission_mode` is `request-review` and, when a model was requested, whose `init.model` equals it, and compares a git fingerprint and a metadata (ctime) scan of the worktree and its git directories before and after the run. The runner detects any change inside the reviewed worktree and its git directories; effects outside them (other paths, network) are prevented only by `agy`'s own permission rules, which are unverified (checklist M7 in `docs/setup.md`).
4. **Exit 0**: stdout is the review output; take the artifact label's model and reasoning effort from the meta file's `model` and `effort` (the configured values; else `<label> (configured)` or `default`, and `inherited`). **Exit 4 or 5**: a failed external run, never saved as a review (see Error Handling). **Exit 3**: the row is unavailable.

### Phase 4: Save & Apply Fixes

A review-only request saves and reports findings without applying fixes. Apply fixes when requested or when review is part of `/flow`. Record completion using `references/completion.md`: a clean review can complete with `None required`; unresolved required fixes or missing review inputs leave it `report-only`.

1. **Save review results** to `docs/review/#{issue_number}/review.md`. The metadata header includes the evidence fields in `references/completion.md` (initially `pending`), branch, base and merge base, review scope with changed-line count, ISO 8601 timestamp, and the reviewer — **including the resolved model and reasoning effort**, using the selected row's artifact label from the reviewer table (Codex: `Codex CLI (model: <resolved model>, reasoning effort: <resolved effort>)`; Antigravity CLI: `Antigravity CLI (model: <meta model>, reasoning effort: <meta effort>)`). Mark a Claude-native review as a fallback. The full review output follows the header verbatim.
2. **Present review results** to the user.
3. **Triage** — the orchestrator classifies each finding per the severity policy below and decides what must be fixed.
4. **Apply fixes** — dispatch the `executor` (`.claude/agents/executor.md`) with the triaged must-fix list. It commits as `fix: address review feedback for #<issue_number>`. A blocked-result comes back to the orchestrator, which answers it or escalates.
5. **Verify the fixes** — the orchestrator reads the fix commits against the findings they claim to resolve, before anything is recorded as fixed. A fix that is incomplete, that addresses a different problem, or that regresses something else goes back to the executor and is re-reviewed; at most 2 returns, then escalate. A delegated artifact that is recorded as complete without being reviewed defeats the point of delegating it, and a Critical finding marked fixed on an incomplete patch is the worst version of that.

### Phase 5: Report

1. **Update review record** — After verification, record each finding's disposition and the fix commit hashes, or `None required`. Set `verified_head` and `review_status` according to `references/completion.md`. Complete reviews must remain tied to the reviewed code, target commit, and issue body. Saving a `Fixes Applied` heading alone never marks a run complete. Recheck freshness after later code, design, target, or requirement changes.
2. **Summarize** — Issues found and resolved, deferrals with rationale, remaining minor findings and suggestions.

## Severity taxonomy and fix policy

One taxonomy is used repository-wide — by this skill, the `code-reviewer` subagent, the shared agent guide in `AGENTS.md`, and CI first-pass review where configured. Because it is shared, triage needs no per-reviewer translation.

| Severity | Meaning | Policy |
| --- | --- | --- |
| **Critical** | Breaks correctness, security, or a documented invariant | Must fix before the PR. Not deferrable — no rationale clears it |
| **Major** | Materially wrong or materially harms maintainability | Must fix before the PR, unless deferred with a recorded rationale |
| **Minor** | Real but small; localized cost | Fix when cheap, otherwise record |
| **Suggestions** | Optional improvement | Discuss; no obligation |

## Review Prompt Template

Used for both `codex exec` (Phase 3A) and the `code-reviewer` subagent (Phase 3C). The "Review Criteria" and "Output Format" sections below are the canonical lists.

```
You are a senior code reviewer. Review the implementation on this feature branch.

## Project Context
- Repository: {repo name from git remote}
- Technology stack: {detected from project files — e.g., Cargo.toml → Rust, package.json → Node.js, etc.}

## Branch
- Current branch: {current branch name}
- Base: {target branch} (merge base: {merge base SHA short})

## Design Reference
{Contents of docs/design/#<issue_number>/design.md, if available.
Otherwise: "No design document available."}

## Requirement Reference
{The issue's Requirements section, from `gh issue view <issue_number>`.
Otherwise: "No issue requirements available."}

## Review Criteria
Please review for:
1. **Bugs & Logic Errors** — Incorrect behavior, off-by-one, null/undefined issues
2. **Security** — Injection, auth issues, secrets exposure, input validation
3. **Performance** — Inefficient algorithms, unnecessary allocations, N+1 queries
4. **Code Quality** — Readability, naming, DRY violations, overly complex logic
5. **Type Safety** — Missing types, unsafe casts, improper use of type system
6. **Error Handling** — Unhandled exceptions, missing edge cases
7. **Test Coverage** — Are new features/changes adequately tested?
8. **Design Adherence** — Does the implementation match the design document?
9. **Requirement Adherence** — Does the branch carry every requirement in the issue?
   Criterion 8 compares the implementation against the design; this one compares
   the branch against the issue. Only this one catches a requirement that was
   dropped before the design was written.

Report gaps and defects, not stylistic nitpicks — code-quality findings must
materially affect maintainability or violate a documented project rule
(.claude/rules/*). Verify claims by reading the code before asserting them.

## Implementation Commits
{git log --oneline output}

## Implementation Diff
{git diff output}

## Output Format
Organize your review as:

### Critical (must fix)
- [file:line] Description

### Major (must fix before PR)
- [file:line] Description

### Minor (fix when cheap)
- [file:line] Description

### Suggestions (nice to have)
- [file:line] Description

### Positive
- Note any well-written code or good patterns

Keep every severity category and state explicitly when it has no findings.
Provide a final verdict: APPROVE, REQUEST_CHANGES, or COMMENT.
```

## Reporting

Report to the user, in whatever shape fits the review:

- Branch, issue number, target branch
- Resolved reviewer, how it was resolved, and its model and reasoning effort
- Review scope and changed-line count
- The review output
- Where the artifact was saved
- Fixes applied, with the fix commit, and whether the executor applied them or they were applied inline
- Any Critical or Major finding left unfixed, with its rationale
- Readiness for `/pr`

## Error Handling

- **`--codex`/`--builtin` given but Codex missing**: Stop and show `npm install -g @openai/codex` install instructions
- **Codex not authenticated**: Prompt user to run `codex login`, or fall through to the Claude-native reviewer with user consent
- **`--agy` given but Antigravity CLI missing**: Stop and show `curl -fsSL https://antigravity.google/cli/install.sh | bash` (or rebuild with `--agy`); when `.claude/scripts/review-agy.sh` itself is missing, run `./setup.sh --refresh`
- **Antigravity CLI not signed in**: Prompt user to run `agy` once and sign in, or to export `GEMINI_API_KEY`, or fall through to the Claude-native reviewer with user consent
- **Configured model or effort rejected by the reviewer CLI**: Report the rejection rather than silently falling back — a demoted review is worse than a failed one, because it looks like it succeeded
  - For the `agy` row, `CONFIG_INVALID` (an invalid `.tarnished/review-agy.json`), `MODEL_MISMATCH` (`init.model` differs from the requested model) and a model or effort that `agy` rejects are failed runs (exit 4); the runner's message names `.tarnished/review-agy.json`. Correct the file on the branch, or set the value to `null` to use `agy`'s own setting
- **No changes on branch**: Inform user that the branch has no implementation changes vs the target branch
- **Diff too large**: Split review by directory and combine results
- **External reviewer execution fails**: Show error output, then offer the Claude-native fallback
  - For the `agy` row, a run that fails the success predicate or the worktree check (runner exit 4 or 5) is a failed run and is never saved as a review. On exit 5 the error output also says: Antigravity CLI changed the worktree during review; inspect `git status` and the listed paths before continuing. Nothing is reverted. The check covers the reviewed worktree and its git directories only: the runner detects any change inside the reviewed worktree and its git directories; effects outside them (other paths, network) are prevented only by `agy`'s own permission rules, which are unverified (checklist M7 in `docs/setup.md`)

## Integration

- **Prerequisite**: Implementation completed with `/implement <issue_number>`
- **Next step**: Create Pull Request with `/pr`
- **CI counterpart**: when a first-pass CI review workflow is configured for the repository, it uses these same criteria and taxonomy. It is opt-in and is not installed by scaffolding
- **Typical workflow**: `/issue` → `/design` → `/implement` → **`/review`** → `/pr`

ARGUMENTS:
$ARGUMENTS
