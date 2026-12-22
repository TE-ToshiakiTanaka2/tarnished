# Workflow: #341 chore: rebind Claude designer to Opus 5.6 (high) and executor to Sonnet 5.6 (high)

The implementation is six literal edits in three mirrored pairs. `docs/design/shared/{data-model,api-spec}.md` are regenerated in the design commit and are not edited during implementation. Steps 1 and 2 are independent. Step 3 states their values, so it runs after them.

Helper used by several checks. It prints a file's YAML frontmatter:

```bash
fm() { awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f' "$1"; }
```

Do not restart the devcontainer while on this branch. The refresh copies `develop`'s `.claude/agents/**` and `.claude/skills/**` over the branch edits and leaves backups under `.tarnished/backups/`. If that happens, restore the branch versions with `git checkout -- <path>`.

## Implementation Steps

### Step 1: Designer pin (FR-1, NFR-3)

- **Action**: In `designer.md` change line 5 from `model: claude-opus-5-5[1m]` to `model: claude-opus-5-6[1m]`. Leave `effort: high` and everything else as it is. Copy the workspace file over the template copy, or make the identical edit there.
- **Files**: `.claude/agents/designer.md`, `templates/claude/.claude/agents/designer.md`
- **Depends on**: nothing
- **Done when**:
  - `fm .claude/agents/designer.md | grep -cx -e 'model: claude-opus-5-6\[1m\]' -e 'effort: high'` prints `2`
  - `cmp .claude/agents/designer.md templates/claude/.claude/agents/designer.md` exits 0
  - `git diff --numstat develop -- .claude/agents/designer.md templates/claude/.claude/agents/designer.md` shows `1	1` for each file

### Step 2: Executor pin (FR-2, NFR-3)

- **Action**: In `executor.md` change line 5 from `model: claude-opus-5-5` to `model: claude-sonnet-5-6` and line 6 from `effort: medium` to `effort: high`. Nothing else changes. Mirror to the template copy.
- **Files**: `.claude/agents/executor.md`, `templates/claude/.claude/agents/executor.md`
- **Depends on**: nothing
- **Done when**:
  - `fm .claude/agents/executor.md | grep -cx -e 'model: claude-sonnet-5-6' -e 'effort: high'` prints `2`
  - `cmp .claude/agents/executor.md templates/claude/.claude/agents/executor.md` exits 0
  - `git diff --numstat develop -- .claude/agents/executor.md templates/claude/.claude/agents/executor.md` shows `2	2` for each file
  - NFR-3, both agents: `git diff -U0 develop -- .claude/agents/ templates/claude/.claude/agents/ | grep -E '^[-+][^-+]' | grep -vE '^[-+](model|effort): '` prints nothing

### Step 3: Model binding table (FR-3, NFR-2)

- **Action**: In the `## Model binding` table of the delegation skill, change the Model and Effort cells of the `designer` and `executor` rows as shown in [design.md](./design.md) :: "Exact edits". No other line changes. Mirror to the template copy.
- **Files**: `.claude/skills/_shared/delegation/SKILL.md`, `templates/claude/.claude/skills/_shared/delegation/SKILL.md`
- **Depends on**: Steps 1, 2
- **Done when**:
  - The rows equal the frontmatter values. Each command prints exactly one line:
    ```bash
    s=.claude/skills/_shared/delegation/SKILL.md
    dm=$(fm .claude/agents/designer.md | sed -n 's/^model: //p'); de=$(fm .claude/agents/designer.md | sed -n 's/^effort: //p')
    em=$(fm .claude/agents/executor.md | sed -n 's/^model: //p'); ee=$(fm .claude/agents/executor.md | sed -n 's/^effort: //p')
    grep -F "| \`designer\` | \`.claude/agents/designer.md\` frontmatter \`model:\` | \`$dm\` | \`.claude/agents/designer.md\` frontmatter \`effort:\` | \`$de\` |" "$s"
    grep -F "| \`executor\` | \`.claude/agents/executor.md\` frontmatter \`model:\` | \`$em\` | \`.claude/agents/executor.md\` frontmatter \`effort:\` | \`$ee\` |" "$s"
    ```
  - `git diff --numstat develop -- "$s" "templates/claude/$s"` shows `2	2` for each file
  - `bash scripts/verify-mirrors.sh` ends with `verify-mirrors: all mirror pairs are byte-identical.`

### Step 4: Whole-change verification (FR-4, FR-5, NFR-1, NFR-2, NFR-4)

- **Action**: Run the checks below on the final tree, which includes the design commit.
- **Files**: none
- **Depends on**: Steps 1-3
- **Done when**:
  - **FR-4**: `git grep -n -E 'claude-opus-5-5|claude-sonnet-5-5' -- .claude .tarnished .codex templates docs/design/shared` prints exactly one line, the `| #333 |` row of `docs/design/shared/data-model.md` ("Schemas / Migrations"). That row is history and does not state a current binding. Any other hit is a miss. `git grep` is used because `.tarnished/backups/` is gitignored restoration material that may already hold the old IDs. Never edit backups.
  - **FR-5**: this command exits 0:
    ```bash
    git diff --quiet develop -- \
      .claude/settings.json templates/claude/.claude/settings.json \
      .claude/agents/code-reviewer.md templates/claude/.claude/agents/code-reviewer.md \
      .tarnished/agent-profile.json templates/agent-workflows/.tarnished/agent-profile.json \
      .codex/config.toml templates/codex/.codex/config.toml \
      .tarnished/review-agy.json templates/agy/.tarnished/review-agy.json \
      .devcontainer/scripts/refresh-assets.sh templates/core/.devcontainer/scripts/refresh-assets.sh
    ```
    Also, `jq -r '.model, .effortLevel' .claude/settings.json` still prints `claude-fable-5-2` then `high`.
  - **Scope**: `git diff --name-only develop...HEAD -- . ':!docs/design'` lists only the six files of Steps 1-3
  - **NFR-1**: `bash scripts/verify-mirrors.sh` passes
  - **NFR-2**: `git grep -l -E 'claude-opus-5-6|claude-sonnet-5-6' -- . ':!docs'` lists only the four agent files and the two delegation `SKILL.md` copies
  - **NFR-4**: every `tests/*.bats` file passes (`bats tests/`). No existing test reads these files (see [design.md](./design.md) :: Implementation Notes), so this is a regression run. If `bats` is not on `PATH` in this container (only `tests/libs/bats-{support,assert}` are vendored), install it the way the environment normally provides it. If that is impossible, record in the PR body that the suite could not run locally and rely on CI

### Step 5 (best-effort, manual): Runtime smoke check

- **Action**: In a Claude Code session on this branch, dispatch `designer` and `executor` with a trivial read-only prompt. Confirm that neither raises an unknown-model or invalid-effort warning, and record the model each reports. Do not restart the devcontainer for this (see the note at the top).
- **Files**: none
- **Depends on**: Steps 1-2
- **Done when**: the PR body records the outcome: confirmed, or not possible in this environment. A failure is a blocker to raise with the orchestrator. Do not work around it by changing a pin. Availability of a model or the `[1m]` suffix depends on the dispatcher runtime.

## Test Strategy

- Structural: `verify-mirrors.sh`, `cmp` per pair, frontmatter `grep -cx` assertions, and the check that the delegation table rows equal the frontmatter values.
- Scope: `git diff`-based checks that only `model:` / `effort:` lines and the two table rows changed (NFR-3), and that the FR-5 files are untouched.
- Regression: the existing bats suite. No new test is added (see design.md for why).
- Runtime: Step 5, best-effort. Whether a model is accepted is decided by the Claude Code runtime, which static checks cannot test.
