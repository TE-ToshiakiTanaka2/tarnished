# Workflow: #336 Add Antigravity CLI (agy) flavor as primary agent and external reviewer

Read [design.md](design.md) first. [research.md](research.md) holds the evidence levels and the manual checklist (M1–M12). bats is not run in CI: run it locally with `npx bats tests/` (bats, shellcheck and python3 are not installed in the dev container) and report the results in the PR.

## Implementation Steps

### Step 1: Agent definition and selection

- Append `agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json` to `AGENT_DEFINITIONS` in `scripts/lib/agents.sh` **and** in the parity block of both `refresh-assets.sh` copies (template + workspace), byte-identical.
- Add `agent_postsh_marker` and `agent_optional_postsh_markers`.
- Add the `dual` install guard to `agent_selection_resolve`.
- Add `agy` lines to the `setup.sh` usage examples (help and prompt are generated).
- Done when: `setup.sh --help` lists `agy` and `--agy`; the FR-1 combinations resolve as in design.md Data Flow §1; `--ai-profile dual --agy` fails; the existing #335 tests pass, with the "unknown id" example changed from `agy` to `gemini`.

### Step 2: `setup_agy` helper

- `templates/agy/.devcontainer/scripts/setup_agy.sh` per design.md Data Flow §2 / §D3: shell rules, `setup_agy` with no arguments, `return 0` on every path, `[WARN]` + manual hint, no `sudo`, never executes `agy`, `AGY_INSTALLER_URL`, `timeout 600`, temp file cleanup.
- Done when: `tests/setup_agy.bats` passes (cases in Test Strategy).

### Step 3: Flavor plugin and assets

- `templates/agy/plugin.sh` (§D2), `templates/agy/.agents/mcp_config.json`, `templates/agy/.devcontainer/devcontainer.json` (`remoteEnv` only).
- Switch `templates/codex/plugin.sh` to `agent_postsh_marker codex` (same marker bytes). Switch the godot before-list to `agent_optional_postsh_markers` + the plugin marker.
- Done when: `tests/plugin_agy.bats` passes, and `plugin_idempotency.bats`, `plugin_tracking.bats`, `godot_plugin.bats` and `common_postsh.bats` still pass.

### Step 4: Shared `.agents` content

- Add `templates/codex/.agents/skills/flow/references/execution-agy.md` (§D4).
- Add the runner sentence to `templates/codex/.agents/skills/review/SKILL.md` step 4.
- Update `templates/codex/AGENTS.md` (distributed agent configuration list).
- Done when: the workspace `.agents/skills` mirror is updated and `verify-mirrors.sh` passes.

### Step 5: Refresh, manifest, updater migration, mirrors

- In both `refresh-assets.sh` copies: derive the code-appended mandatory rows from agent destinations (Data Flow §5), and limit own-destination evidence in `agent_enabled` to `codex` inside the frozen Codex branch (§D7 "Agent evidence"; `load_agent_evidence` untouched). Keep the FR-5 invariant (warn + exit 0).
- Add `.agents/mcp_config.json` to `MANIFEST_EXCLUDE_GLOBS`.
- Append the #335 updater hash to `scripts/lib/refresh-legacy.json`. Save `tests/fixtures/refresh-assets.pre-336.sh` from `git show 091017e:templates/core/.devcontainer/scripts/refresh-assets.sh`.
- Change `scripts/verify-mirrors.sh`: split the `.agents` pair into `.agents/skills`, and add the `mcp_config.json` and `setup_agy.sh` pairs.
- Done when: `refresh_assets.bats`, `agent_definition.bats` and `setup_upgrade.bats` pass with the new cases, and `scripts/verify-mirrors.sh` passes.

### Step 6: Reviewer runner and `/review`

- `templates/claude/.claude/scripts/review-agy.sh` (§D5, api-spec): `#!/bin/bash`, `set -euo pipefail`, `print`-style messages to stderr, temp files only under `mktemp -d` outside the worktree, trap cleanup, `GIT_OPTIONAL_LOCKS=0`.
- `.claude/skills/review/SKILL.md`:
  - the `argument-hint` and Usage lines;
  - the table row;
  - Phase 3D;
  - the rung 3 example;
  - Phase 4 label example;
  - Error Handling.
- Done when: `tests/review_agy.bats` passes, and the `agent_definition.bats` "every reviewer-table id is a known agent" test passes with `agy`.

### Step 7: Workspace dogfooding

- Mirrors: `.claude/scripts/review-agy.sh`, `.claude/skills/review/SKILL.md`, `.agents/skills/...`, `.agents/mcp_config.json`, `.devcontainer/scripts/setup_agy.sh`, both `refresh-assets.sh`.
- Hand edits:
  - the `# Antigravity CLI Setup` block in `.devcontainer/scripts/post.sh`, between the Codex and plugin blocks;
  - `remoteEnv.PATH` in `.devcontainer/devcontainer.json`;
  - the `agy` gitignore block after the `.agents` block in `.gitignore`.
- Done when: `scripts/verify-mirrors.sh` passes, and `bash -n` passes on `post.sh`.

### Step 8: Documentation

- `docs/setup.md` (including the Antigravity CLI "Verification status" note listing unrun checklist items), `docs/maintenance.md`, `README.md`, repository `AGENTS.md` (§D9).
- Done when: every new flag, file, marker and mirror pair named in design.md appears in the relevant document.

### Step 9: Cross-version and selection tests

- `agent_selection.bats`: the FR-1 combinations plus `--agy`, `--codex --agy`, `--primary agy --reviewer none` and `dual --agy`. Profile and manifest round trip with `agy` ids.
- `refresh_assets.bats`: gating and the pre-336 fixture cases (below).

### Step 10: Final verification

- `npx bats tests/` (report the known environment-caused failure separately).
- `scripts/verify-mirrors.sh`.
- `bash -n` on every changed shell file. Run shellcheck if it can be installed; otherwise report it as unavailable.
- Grep the distributed trees for Gemini model IDs. Expected: none, since no `gemini-` model string appears in `templates/` (NFR-1).
- Manual checklist M1–M12 (research.md). It needs a user who can sign in, which this run does not have. The PR states which items were run and which were not. Every unrun item is listed as unverified in `docs/setup.md`'s Antigravity CLI "Verification status" note, which says the reviewer path is not yet verified end to end against a signed-in CLI (design.md §D9).

## Task Dependencies

```
Step 1 ──► Step 2 ──► Step 3 ──► Step 7
   │                    ▲
   ├──► Step 5 ─────────┘
   ├──► Step 4 ──► Step 7
   └──► Step 6 ──► Step 7
Steps 1–7 ──► Step 8, Step 9 ──► Step 10
```

Step 5 needs the definition row (the parity block). Step 3's plugin needs `agent_postsh_marker` (Step 1) and `setup_agy.sh` (Step 2).

## Test Strategy

### Unit Tests

**`tests/setup_agy.bats` (new)**. HOME is a temp dir. PATH holds mocks for `sudo` and `agy` that record their invocations. The installer comes through `AGY_INSTALLER_URL=file://<mock installer>`. Each case runs under `set -e` in a subshell, sourcing the helper the way `post.sh` does.

- Already installed (`$HOME/.local/bin/agy` executable): no download (the installer mock records nothing), "already installed" output, return 0.
- Successful install: the mock installer creates `$HOME/.local/bin/agy`; output includes "installed", the Google sign-in line, the `GEMINI_API_KEY` + `modelProvider` line and the rebuild note; return 0.
- Download failure (missing `file://` path): `[WARN]` + manual hint; return 0.
- Installer exits 1: `[WARN] … failed (exit 1)`; return 0.
- Installer hangs: with the timeout shortened through a test seam (`timeout --kill-after` is used, and 124 and 137 both count as a timeout): `[WARN] … did not finish within`; return 0. `timeout` missing: `[WARN]`; return 0.
- Installer succeeds but no binary: `[WARN] agy was not found`; return 0.
- Neither `curl` nor `wget` (PATH stripped): `[WARN]`; return 0.
- Across all cases: the `sudo` mock never runs; the `agy` mock never runs; `$HOME/.gemini` does not exist afterwards; temp files are removed.

**`tests/review_agy.bats` (new)**. A mock `agy` on PATH reads stdin, records argv and stdin to files, and emits scripted NDJSON. The worktree is a temp git repository.

- Probe: no binary → 3. `models` prints "Error: Please sign in…" → 3. The same with `GEMINI_API_KEY=x` → 0 with `auth=api-key`. `models` lists models → 0 with `auth=account`. A binary only in `$HOME/.local/bin` is found.
- Argv: contains `--input-format stream-json --output-format stream-json --disable-slash-commands --settings`, and none of `-p`, `--mode`, `--model`, `--effort`, `--dangerously-skip-permissions`.
- Settings: the five deny rules are present. The user's saved allow, ask and deny rules are carried over. `agentMode` is `""`. `modelProvider` is present only on the api-key path. The saved settings file is byte-identical after the run.
- Stdin: exactly one line; it parses as JSON; `.message.content` equals the prompt file byte for byte, including a 300 KB prompt with quotes, backslashes and newlines.
- Success: one `init` with `permission_mode: "request-review"`, one `result` with `SUCCESS` and a line `**Overall**: APPROVE` → exit 0, stdout equals the response, meta `model: "default"`, `effort: "inherited"`. With a saved `model` label → `"<label> (configured)"`.
- Failure cases, each exit 4: `status: "ERROR"`; `status: "WAITING"`; empty response; whitespace-only response; no complete verdict line (including a verdict only as a substring inside a longer line); no `init` event; two `init` events; `init.permission_mode` other than `request-review`; no `result` event; two `result` events; `agy` exits 1 with a `SUCCESS` result; non-JSON garbage only; timeout (`--timeout 1`, mock sleeps); a change scan that cannot complete (an unreadable directory in the worktree).
- Change detected, each exit 5 even when the mock reports `SUCCESS`: the mock writes an untracked file; modifies a tracked file; stages a change; creates a commit; creates a new ignored directory; changes the content of an already-ignored file; edits `.git/config`; deletes a tracked or ignored file. The same cases for a linked worktree, whose git directories lie outside the worktree path.
- The runner itself leaves the worktree unchanged in every case (compare `git status --porcelain --ignored`).
- `jq`, `sha256sum` or `find` missing (PATH stripped) → 3. Probe: `agy models` hanging past the probe deadline is bounded (`--kill-after`) and falls through to the API-key check. `--meta-file` that is a symlink, a non-regular file, in a missing directory, or inside the worktree or its git directories → 2; a valid one is written atomically and contains `effort: "inherited"`.

**`tests/agent_definition.bats` (modified)**

- Accessors cover three rows; `agy` fields are as specified.
- The "unknown id" test uses `gemini`.
- `agent_postsh_marker` returns `# Codex CLI Setup`, `# Antigravity CLI Setup` and `# Claude Code Setup`. `agent_optional_postsh_markers` returns codex then agy.
- Parity block byte identity (existing test).
- Agent destinations: `templates/<id>/<dst>` exists for every agent destination; shared destinations are catalog rows.
- `templates/agy/plugin.sh` has `plugin_name` = `agy` (existing generic test).
- The reviewer-table ids include `agy` and are known.

### Integration Tests

**`tests/plugin_agy.bats` (new; uses the scaffold helpers of `plugin_tracking.bats` / `plugin_idempotency.bats`)**

- `--agy` scaffold: `.agents/mcp_config.json` equals the template; `AGENTS.md` and `.agents/skills/flow/references/execution-agy.md` are present; `setup_agy.sh` is executable; `devcontainer.json` has `remoteEnv.PATH` ending in `:/home/vscode/.local/bin`, and the other keys are unchanged; no `GEMINI.md`, `.agents/rules`, `.agents/workflows` or `.agents/agents`.
- post.sh: exactly one `# Antigravity CLI Setup` line, placed after `# Claude Code Setup` and before `# Claude Code Plugin Setup`. With `--codex --agy`, the order is mise → Claude Code → Codex → Antigravity → plugins. `bash -n post.sh` passes.
- Godot added after scaffolding in an `agy` project: the godot block lands before `# Antigravity CLI Setup`.
- `.gitignore`: the `agy` marker appears exactly once, after `.agents/*`; `git check-ignore` reports `.agents/mcp_config.json` as not ignored and `.agents/other` as ignored; the existing marker lines are byte-identical.
- Idempotency: a second `plugin_post_copy` produces byte-identical `post.sh`, `.gitignore` and `devcontainer.json`.
- Nothing is created under `$HOME/.gemini` during scaffolding.
- Manifest: `.agents/mcp_config.json` is not hash-tracked; `scaffold_options` carry the `agy` ids.

**`tests/agent_selection.bats` (modified)**

- The four FR-1 acceptance combinations scaffold successfully (or resolve, at the resolver level, plus one end-to-end scaffold per combination). Each has the profile values from design.md Data Flow §1.
- `--agy` → reviewer `agy`. `--codex --agy` → reviewer `codex`, installed `claude, codex, agy`.
- `--ai-profile dual --agy` → exit 1 with the message; `--ai-profile dual --codex` still succeeds.
- Round trip: a profile or manifest written for each `agy` selection reads back to the same selection through `agent_selection_from_options`.
- The interactive prompt lists `agy` for both roles.

**`tests/refresh_assets.bats` (modified)**

- Default catalog, `agy` named in the profile → `.agents/mcp_config.json` installed and `.agents/skills` refreshed.
- Claude-only project → `.agents/mcp_config.json` not installed. Codex-only → not installed.
- `agy` named in the profile, `.agents/mcp_config.json` edited → backed up, then replaced (refresh contract).
- **B1, user file preserved.** Fixture: a user-authored `.agents/mcp_config.json` with distinct bytes. In each of the projects below, a container-start refresh leaves it byte-for-byte unchanged, creates no `.tarnished/backups/*/.agents/mcp_config.json`, and adds no `.agents/mcp_config.json` entry to `refresh-state.json`:
  - Claude-only (ids name only `claude`);
  - Codex-only (ids name `claude`, `codex`);
  - pre-#335 Codex (no ids, `codex-main`, `.agents/skills` present);
  - no profile and no manifest.

  The same assertion holds for setup `--refresh` and root `--upgrade` on a Claude-only project (`setup_upgrade.bats`).
- **B1, file presence is not agy evidence.** With no ids naming `agy`, `agent_enabled agy` fails even though `.agents/mcp_config.json` exists. With only `.agents/mcp_config.json` (no `.agents/skills`), the shared gate stays off and no `.agents/skills` is installed.
- **Workspace shape.** An unrendered profile, no manifest, and `.agents/mcp_config.json` + `.agents/skills` present: `.agents/mcp_config.json` is not reconciled, and `.agents/skills` is refreshed.
- **Malformed `agy` profile.**
  - `primary_agent_id: "agy"` with a malformed `installed_agents` (a string), no manifest → still enabled; the file is refreshed.
  - Every identifier field malformed or unrendered, no manifest → disabled. The live `.agents/mcp_config.json` and its existing state entry are unchanged, nothing is deleted or backed up, `.agents/skills` is still refreshed, and the invalid-profile warning is printed.
  - A missing manifest with a valid profile → enabled.
- **Codex unchanged.** No ids and `.codex/config.toml` present → Codex enabled (destination evidence kept). The 071986d case (`{"ai_profile":"codex-main","installed_agents":"codex"}`, no manifest, no files) → Codex enabled. The existing #335 gating tests pass without modification.
- `use_default_managed_paths` false with custom mappings → no `agy` row appended.
- The effective catalog passes `valid_catalog`; no duplicate `.codex/config.toml` row.
- Cross-version: the `refresh-assets.pre-336.sh` fixture run against the new upstream, in a Claude-only project, does not install `.agents/mcp_config.json`. In an `agy` project it refreshes `.agents/skills` and does not install `.codex/config.toml`.
- `--refresh` / root `--upgrade` replace an installed updater whose bytes equal the fixture (`setup_upgrade.bats`).
- Manifest exclusion: agent destinations are in `MANIFEST_EXCLUDE_GLOBS`.

### Edge Cases

- `agy` installed by the user elsewhere on PATH: `setup_agy` skips; the runner uses it.
- `GEMINI_API_KEY` set and signed in: account wins.
- Saved settings are invalid JSON: the runner proceeds with no user rules, and the file is untouched.
- A worktree with pre-existing uncommitted changes: a successful review is still exit 0.
- A prompt whose first character is `/`: sent as text (`--disable-slash-commands`; the stdin content is verified).
- `post.sh` without the plugin marker (Claude plugins disabled): the `agy` block is appended at the end (`post_sh_add_block` fallback).
- A target project without `.devcontainer/devcontainer.json` (add-module paths skip agents): the overlay merge is skipped.
