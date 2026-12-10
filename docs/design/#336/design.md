# Design: #336 Add Antigravity CLI (agy) flavor as primary agent and external reviewer

## Context

Tarnished generates devcontainer projects for AI coding agents. #335 replaced the fixed Claude/Codex pair with one agent definition (`scripts/lib/agents.sh :: AGENT_DEFINITIONS`), independent `--primary` / `--reviewer` roles, an `--<id>` install flag per optional agent, vendor-neutral shared `.agents` assets, capability-gated refresh, and a reviewer table in `/review`. This issue adds a third agent on that model: Google's **Antigravity CLI**, command `agy`.

Settled inputs (not reopened here): id and flag `agy`, display "Antigravity CLI"; `dual` is not extended to `agy`; authentication is guidance text only, with no writes under `~/.gemini` and no persistent volume; no Gemini model ID in any distributed file; no `GEMINI.md`, `.agents/workflows/` or `.agents/rules/`; this repository's devcontainer dogfoods `agy` as it does Codex; Claude assets are always installed, including when `agy` is primary.

`agy` is closed-source, self-updating and cannot be pinned, and nothing signed-in could be observed while designing. Every external fact used below carries an evidence level from [research.md](research.md) (**verified-by-run**, **verified-by-help**, **documented-only**). The design treats documented-only behaviour defensively, but not every such behaviour is backstopped (§D5 "Fail-safe rule"):

- **Inside the worktree and its git directories.** The runner detects any change independently of `agy`, and a changed run is never reported as a review.
- **Outside those trees.** Writes to other paths and network access are prevented only by `agy`'s own permission rules. Those rules are documented-only and stay unverified until checklist M7 is run. Where the issue body and the sources disagree, the sources win (research.md, "Contradictions").

### Requirement trace

| Requirement | Design section | Tests (workflow.md) |
| --- | --- | --- |
| FR-1 Selection | §D1 | `agent_selection.bats`, `agent_definition.bats` (Step 1, 9) |
| FR-2 Flavor template | §D2 | `plugin_agy.bats` (Step 3) |
| FR-3 CLI installation | §D3 | `setup_agy.bats`, `plugin_agy.bats` ordering (Step 2, 3) |
| FR-4 Assets | §D4 | `plugin_agy.bats`, `verify-mirrors.sh`, manual M5/M6 |
| FR-5 Reviewer path | §D5 | `review_agy.bats` (Step 6), manual M3/M4/M7–M11 |
| FR-6 Authentication guidance | §D3 (guidance), §D5 (per-run API key) | `setup_agy.bats` (no `~/.gemini`, guidance text), `review_agy.bats` (settings untouched) |
| FR-7 Gitignore | §D6 | `plugin_agy.bats` |
| FR-8 Refresh, manifest, mirrors | Data Flow §5, §D7 (incl. "Agent evidence") | `refresh_assets.bats` (gating, B1 user-file preservation, Codex unchanged), `setup_upgrade.bats` (`--refresh` / root `--upgrade` preservation), `agent_definition.bats`, `verify-mirrors.sh` (Step 5) |
| FR-9 Workspace dogfooding | §D8 | `verify-mirrors.sh` |
| FR-10 Documentation and tests | §D9, workflow.md | all of the above |
| NFR-1 No pinned model IDs | §D5 "Model and effort", §D4 | `review_agy.bats` (no `--model` / `--effort`), grep check in Step 10 |
| NFR-2 Container start never blocked | §D3 | `setup_agy.bats` (installer unreachable / failing / hanging) |
| NFR-3 Verified flags | research.md, §D5 "Fail-safe rule" | `review_agy.bats` fail-safe cases, manual checklist |
| NFR-4 Conventions | §D2, §D6, §D7, "Compatibility" | `plugin_tracking.bats`, `plugin_idempotency.bats`, parity tests |

## Architecture Overview (delta)

```
scripts/lib/agents.sh                 + row  agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json
                                      + agent_postsh_marker / agent_optional_postsh_markers (derived)
                                      ~ dual rejects installing a non-dual agent
templates/agy/                        NEW flavor (modelled on templates/codex/)
├── plugin.sh                         plugin_name=agy; copy, post-copy (setup_agy block, devcontainer
│                                     overlay, gitignore block); shared assets through common.sh
├── .agents/mcp_config.json           agy-owned destination (context7)
└── .devcontainer/
    ├── devcontainer.json             merge overlay: remoteEnv PATH += /home/vscode/.local/bin
    └── scripts/setup_agy.sh          setup_agy(): official installer, no sudo, never runs agy
templates/codex/.agents/skills/flow/references/execution-agy.md   NEW (shared tree)
templates/claude/.claude/scripts/review-agy.sh                    NEW reviewer runner (probe + run)
templates/claude/.claude/skills/review/SKILL.md                   + agy row, Phase 3D, --agy
templates/codex/.agents/skills/review/SKILL.md                    + runner note
templates/core/.devcontainer/scripts/refresh-assets.sh           ~ parity block + derived agent rows
templates/languages/godot/plugin.sh                               ~ before-markers derived
scripts/lib/common.sh                 + MANIFEST_EXCLUDE_GLOBS .agents/mcp_config.json
scripts/lib/refresh-legacy.json       + #335 updater hash (091017e)
scripts/verify-mirrors.sh             ~ .agents pair split; + mcp_config.json, setup_agy.sh pairs
workspace: .agents/mcp_config.json, .devcontainer/scripts/setup_agy.sh, post.sh block,
           devcontainer.json remoteEnv, .gitignore block, .claude/... mirrors
```

`agy` reads the same shared `.agents/skills` and `AGENTS.md` as Codex (`reads_shared = true`), so no lifecycle text is duplicated. The only `agy`-owned project file is `.agents/mcp_config.json`. The reviewer runner lives under `.claude/scripts/` because Claude assets are installed in every project (settled decision 7). Every session can therefore reach it, whichever agent drives the session and whether or not `.agents/` exists.

## Module Structure (delta)

| Path | Status | Purpose |
| --- | --- | --- |
| `scripts/lib/agents.sh` | modified | `agy` row; derived post.sh marker helpers; `dual` install guard |
| `templates/core/.devcontainer/scripts/refresh-assets.sh` + workspace copy | modified | parity block gains the `agy` row; the code-appended mandatory rows are derived from agent destinations; own-destination evidence in `agent_enabled` is limited to the frozen pre-identifier-key agent (`codex`) |
| `scripts/lib/common.sh` | modified | `.agents/mcp_config.json` in `MANIFEST_EXCLUDE_GLOBS` |
| `scripts/lib/refresh-legacy.json` | modified | append the #335 updater hash |
| `tests/fixtures/refresh-assets.pre-336.sh` | new | bytes of the #335 updater, for the cross-version test |
| `templates/agy/plugin.sh` | new | flavor plugin |
| `templates/agy/.agents/mcp_config.json` | new | context7 MCP server |
| `templates/agy/.devcontainer/devcontainer.json` | new | `remoteEnv` PATH overlay |
| `templates/agy/.devcontainer/scripts/setup_agy.sh` | new | `setup_agy()` |
| `templates/codex/.agents/skills/flow/references/execution-agy.md` | new | `agy` execution guidance (shared tree) |
| `templates/codex/.agents/skills/review/SKILL.md` | modified | runner note for the `agy` row |
| `templates/claude/.claude/scripts/review-agy.sh` | new | probe and read-only review run |
| `templates/claude/.claude/skills/review/SKILL.md` | modified | reviewer row, `--agy`, Phase 3D, error handling |
| `templates/languages/godot/plugin.sh` | modified | before-markers derived from the agent definition |
| `templates/codex/AGENTS.md` | modified | mention `.agents/mcp_config.json` among distributed agent configuration |
| `scripts/verify-mirrors.sh` | modified | split `.agents` pair; new pairs |
| `setup.sh` | unchanged in logic | help, prompt, flag parsing, plugin loading are already derived from the definition (#335); only the usage examples gain `agy` lines |
| Workspace mirrors (`.claude/`, `.agents/`, `.devcontainer/`) | modified | dogfooding (§D8) |
| `docs/setup.md`, `docs/maintenance.md`, `README.md`, repository `AGENTS.md` | modified | §D9 |
| `tests/*.bats` | new / modified | workflow.md "Test Strategy" |

## Interface Design (delta)

### Public API / Functions

Full signatures, inputs, outputs and errors are in [api-spec.md](api-spec.md). In summary:

- **CLI**: `--agy`, `--primary agy`, `--reviewer agy` (all generated from the definition); `/review --agy`.
- **`scripts/lib/agents.sh`**: `agent_postsh_marker <id>` → `# <display> Setup`; `agent_optional_postsh_markers` → one marker per optional agent, definition order.
- **`setup_agy`** (sourced into `post.sh`): no arguments, always `return 0`. Environment: `AGY_INSTALLER_URL`.
- **`.claude/scripts/review-agy.sh`**: `--probe`; `--worktree <dir> --prompt-file <file> [--meta-file <file>] [--timeout <s>]`. Exit codes 0 / 2 / 3 / 4 / 5.
- **Plugin**: `templates/agy/plugin.sh` with `plugin_name`, `plugin_description`, `plugin_copy`, `plugin_post_copy`.

### Type Definitions (delta)

**Agent definition row** (`id|display|command|install|reads_shared|destinations`):

```
agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json
```

The row is appended after `codex`, so definition order (help, prompt, default reviewer, plugin load order, reviewer rung 3 order) is `claude`, `codex`, `agy`.

**Runner metadata** (`--meta-file`, JSON):

```json
{
  "reviewer": "agy",
  "auth": "account | api-key",
  "model": "<label> (configured) | default",
  "effort": "inherited",
  "status": "SUCCESS | <agy status> | ERROR | TIMEOUT | NO_RESULT | WORKTREE_CHANGED | UNAVAILABLE",
  "conversation_id": "<id or empty>",
  "worktree_unchanged": true
}
```

**Session settings passed to `agy`** (`--settings`, inline JSON, never saved), built by the runner:

```json
{
  "agentMode": "",
  "toolPermission": "request-review",
  "allowNonWorkspaceAccess": false,
  "artifactReviewPolicy": "always-proceed",
  "disableSlashCommands": true,
  "permissions": {
    "allow": ["<user's saved allow rules>"],
    "ask":   ["<user's saved ask rules>"],
    "deny":  ["<user's saved deny rules>", "write_file(*)", "command(*)", "mcp(*)",
              "read_url(*)", "execute_url(*)"]
  },
  "modelProvider": "gemini"
}
```

`modelProvider` is present only on the API-key path. `artifactReviewPolicy: always-proceed` governs only whether the agent stops for review of its own plan artifacts; it "doesn't affect file edits" (documented-only), and every write is denied anyway.

## Data Flow

### 1. Selection (scaffold, FR-1)

The #335 resolver handles `agy` with no new code beyond the row. The derived outcomes:

| Invocation | primary | reviewer | installed | `ai_profile` | `primary_agent` / `review_agent` | `codex_enabled` |
| --- | --- | --- | --- | --- | --- | --- |
| `--agy` | claude | agy | claude, agy | `claude-main` | Claude Code / Antigravity CLI | `false` |
| `--primary claude --reviewer agy` | claude | agy | claude, agy | `claude-main` | Claude Code / Antigravity CLI | `false` |
| `--primary agy` | agy | claude | claude, agy | `claude-main` | Antigravity CLI / Claude Code | `false` |
| `--primary agy --reviewer claude` | agy | claude | claude, agy | `claude-main` | Antigravity CLI / Claude Code | `false` |
| `--primary agy --reviewer codex` | agy | codex | claude, codex, agy | `claude-main` | Antigravity CLI / Codex CLI | `true` |
| `--primary codex --reviewer agy` | codex | agy | claude, codex, agy | `codex-main` | Codex CLI / Antigravity CLI | `true` |
| `--codex --agy` | claude | codex | claude, codex, agy | `claude-main` | Claude Code / Codex CLI | `true` |
| `--primary agy --reviewer none` | agy | none | claude, agy | `claude-main` | Antigravity CLI / Manual review | `false` |
| `--ai-profile dual --agy` | — | — | — | error | — | — |

The default reviewer is the first installed non-primary agent in definition order (#335), so `--codex --agy` reviews with Codex. The `ai_profile` of an `agy`-primary selection is `claude-main`: the legacy projection is frozen (only a Codex primary maps to `codex-main`) and its consistency rule (`claude-main ⇒ primary ≠ codex`) accepts it. Readers use the identifier keys, which every `agy` profile carries.

**`dual` stays Claude + Codex (settled decision 2).** The role rule's first clause makes *every installed agent* primary under `dual`. Installing `agy` into a `dual` project would therefore extend `dual` to `agy`. `agent_selection_resolve` rejects `--ai-profile dual` combined with an install of any agent outside dual's frozen set (the always agents plus `codex`): `dual is a legacy profile for Claude Code + Codex CLI and cannot install <display>; use --primary/--reviewer instead`. Read-back (`agent_selection_from_options`) is unchanged. No shipped setup has ever produced a dual selection containing `agy`, so tightening read-back would buy nothing.

**Interactive prompt and help** list `agy` automatically (both iterate `agent_ids`). `setup.sh --help` "Available Agents" gains `agy  Antigravity CLI` and `--agy  Install Antigravity CLI (optional agent; no role by itself)`.

**Plugin load order**: core → agent-workflows → languages → services → claude → optional agents in definition order (`codex`, then `agy`) → GitHub Actions. Add-module mode skips agent plugins, as before.

### 2. Installation (container create, FR-3, NFR-2)

`post.sh` blocks after scaffolding, for `--codex --agy` with a language:

```
# mise Runtime Setup
# Claude Code Setup
<language / service blocks>
# Codex CLI Setup
# Antigravity CLI Setup
# Claude Code Plugin Setup
```

The `agy` plugin inserts its block with `post_sh_add_block "$post_sh" "$(agent_postsh_marker agy)" "# Claude Code Plugin Setup"`. Codex's plugin runs first and inserts its own block before the same marker. As a result the agent CLI blocks keep definition order whichever subset is installed. Without Codex, the `agy` block directly precedes the plugin block. `agy` is not an npm package, so a Node.js bump does not remove it. Its position relative to the mise block carries no runtime dependency; it is placed with the agent CLI blocks for uniformity and so that later language blocks land above it.

`setup_agy` flow:

1. If `$HOME/.local/bin/agy` is executable, or `command -v agy` succeeds → print `already installed` with the path, print the guidance, `return 0`. Presence is tested with `-x` and `command -v` only; **`agy` is never executed** (not even `--version`), because any run creates `~/.gemini` state (verified-by-run).
2. If neither `curl` nor `wget` exists, or `timeout` is missing → `[WARN]` + manual hint, `return 0`.
3. Download `${AGY_INSTALLER_URL:-https://antigravity.google/cli/install.sh}` into a `mktemp` file (`curl -fsSL --max-time 60` / `wget -q -T 60`). On failure → `[WARN] Could not download the Antigravity CLI installer from <url>` + manual hint, `return 0`.
4. Run `timeout --kill-after=30 600 bash "$installer"` with no arguments (default target `~/.local/bin`): SIGTERM at 600 s, SIGKILL 30 s later. A nonzero exit is a `[WARN]` + manual hint and `return 0`; 124 and 137 both count as timeouts. The temp file is removed on every path.
5. If `$HOME/.local/bin/agy` is still not executable → `[WARN]` + hint, `return 0`.
6. Print `Antigravity CLI installed`, then the guidance (FR-6), then a PATH note when `~/.local/bin` is not on the current PATH ("open a new terminal; the devcontainer adds it through remoteEnv").

Manual hint text: `Install manually later: curl -fsSL https://antigravity.google/cli/install.sh | bash`.

Guidance text (FR-6):

```
  To authenticate, run: agy   (sign in with your Google account; in a container, open the
                               printed URL and paste the code back)
  Or use a Gemini API key: export GEMINI_API_KEY=<key> and set "modelProvider": "gemini" in
                           ~/.gemini/antigravity-cli/settings.json
  Sign-in is not persisted across container rebuilds; sign in again after a rebuild.
```

### 3. Assets (scaffold, FR-4)

`plugin_copy` copies `templates/agy/.agents/mcp_config.json` to `<target>/.agents/mcp_config.json` with `copy_with_confirm`, and calls `install_shared_agent_assets "$target_dir" agy "${PLUGIN_DIR}/.."`. That call copies `AGENTS.md` and `.agents/skills`, including the new `flow/references/execution-agy.md`, once per run whichever reading agent asks first. `.agents/agents/`, `.agents/rules/`, `.agents/workflows/` and `GEMINI.md` are not shipped.

### 4. Gitignore (scaffold, FR-7)

`plugin_post_copy` calls `ensure_shared_agent_gitignore "$target_dir" agy` first. That writes the unchanged `# Codex Agent Skills (track shared workflow skills)` block with `.agents/*` when it is absent. It then appends the new `agy` block after it, so the re-include wins (last match wins in `.gitignore`):

```
# Antigravity CLI (track workspace MCP config)
!.agents/mcp_config.json
```

### 5. Refresh (container start, `--refresh`, root `--upgrade`, FR-8)

1. Catalog load (unchanged): with `use_default_managed_paths: true`, the upstream `templates/agent-workflows/.tarnished/refresh.json` catalog is used.
2. **Mandatory rows (changed)**. Today the updater appends `.claude/settings.json` and `.codex/config.toml` in code. It now appends `.claude/settings.json` plus one row per agent destination, derived from the parity block: `{src: "templates/<id>/<dst>", dst: <dst>}`. For Codex this is exactly the existing row. For `agy` it is `templates/agy/.agents/mcp_config.json → .agents/mcp_config.json`. The existing dedupe (skip when a row already covers the destination) and `valid_catalog` still apply. Custom or empty mappings (`use_default_managed_paths` absent or false) never enter this path, as before.
3. Gating (`compute_agent_gates`). `agy` is enabled **only** when the profile or the manifest names it (`installed_agents`, `primary_agent_id`, `review_agent_id`). The existence of `.agents/mcp_config.json` is **not** evidence. Own-destination evidence becomes part of the frozen pre-identifier-key rules and applies to `codex` alone (§D7 "Agent evidence"). `row_gated_off` skips `.agents/mcp_config.json` for a disabled `agy`. That means no reconcile, no backup and no state change for that row, so a developer's own workspace MCP file in a project that never selected `agy` is never touched. `execution-agy.md` refreshes with the rest of `.agents/skills` under the shared gate, which an enabled `agy` (`reads_shared = true`) or an existing `.agents/skills` turns on.

Why the `agy` row is **not** added to the default `refresh.json`: every updater already installed downstream (the #335 updater, and older ones) reads the **upstream** catalog. None of them knows `agy`, and `.agents/mcp_config.json` lies under no destination they gate. A catalog row would therefore install the file into every existing project at its next container start, including Claude-only and Codex-only projects. A row appended in code is read only by updaters that also gate it. This deviation from FR-8's wording was accepted at design review; FR-8's text is amended to match.

### 6. Reviewer resolution and run (`/review`, FR-5)

Rows of the reviewer table, in table order: `codex`, `agy`, `claude`. The `agy` row:

| Field | Value |
| --- | --- |
| Id / Display | `agy` / Antigravity CLI |
| Flags | `--agy` |
| Kind | external CLI |
| Availability | `bash .claude/scripts/review-agy.sh --probe` exits 0 (binary present **and** signed in or `GEMINI_API_KEY` set) |
| Invocation | Phase 3D: `review-agy.sh --worktree … --prompt-file … --meta-file …` |
| Model / effort source | `~/.gemini/antigravity-cli/settings.json :: model` as `<label> (configured)`, else `default`; effort `inherited` (`agy`'s own session setting, not resolved by the runner; no documented settings key; `--effort` is not passed) |
| Artifact label | `Antigravity CLI (model: <label (configured) \| default>, reasoning effort: inherited)` |
| When unavailable | Not installed: `curl -fsSL https://antigravity.google/cli/install.sh \| bash`, or rebuild with `--agy`. Not signed in: run `agy` once and sign in, or export `GEMINI_API_KEY` |

**The ladder and its rules are unchanged.** The `agy` row goes through exactly the rules the `codex` row uses:

- **Explicit flag.** An unavailable row stops with that row's hint (rung 1).
- **Configured reviewer.** It is used only when its availability check passes; otherwise resolution falls through the ladder (rung 2).
- **Any available external reviewer.** The first available external row in table order that is not the active session's agent (rung 3). From a Claude session with both CLIs installed this is `codex`; from an `agy` session it is `codex`, never `agy` itself.
- **Fallback.** A fresh-context reviewer (rung 4): Claude `code-reviewer`; in an `agy` session, `invoke_subagent` with a clean context, per `execution-agy.md`.
- **Failed external run.** The existing Error Handling rule applies: "External reviewer execution fails: show error output, then offer the Claude-native fallback". The `.agents` projection offers its fresh-context fallback.

Only two things are row-specific, and they live in the row's own columns, not in new rules:

1. **Availability check.** The row's availability check is the runner's probe. Unlike Codex's `command -v codex`, it folds sign-in into availability, because an unauthenticated `agy` run blocks for about 61 s instead of failing.
2. **Failed-run definition** (the one addition N1 calls for). A runner exit of 4 (fails the success predicate) or 5 (worktree changed) is a failed external run, handled by the rule above, and is **never saved as a review**.

The shared failed-run rule is not changed for any row.

Run sequence (`review-agy.sh`, run from the session's project root, not from the diff under review):

1. Resolve the binary (`command -v agy`, else `$HOME/.local/bin/agy`). Check that `jq`, `git`, `timeout`, `sha256sum` and `find` exist. Validate `--meta-file`. Run the probe (§D5).
2. Build the session settings (shape above) with `jq` from the user's saved `~/.gemini/antigravity-cli/settings.json` (read only; unreadable or invalid → no user rules).
3. Resolve the scan roots: the worktree, `git rev-parse --absolute-git-dir` and `--git-common-dir`, without nesting. Record the git fingerprint F1.
4. Write one NDJSON line `{"event":"user","message":{"content":<prompt file>}}` with `jq -nc --rawfile` into a temp file outside the worktree.
5. Create the change-scan marker outside the scanned trees, and wait until the filesystem clock has moved past its timestamp. It is the last thing created before `agy` starts.
6. Run from the worktree, with stdin from that file (so stdin closes after the one turn):
   `timeout --kill-after=30 <t> agy --input-format stream-json --output-format stream-json --disable-slash-commands --settings "<json>"`
7. Change check:
   - Metadata scan: every file or directory under the scan roots whose ctime is newer than the marker.
   - Fingerprint F2, compared with F1.
   - Any change → exit 5 (`WORKTREE_CHANGED`): list the changed entries and keep no response, whatever the run reported.
   - A scan that cannot complete (for example, an unreadable directory) → exit 4.
8. Success predicate (all required; otherwise exit 4 with the reason, the `error` field and the tail of stderr):
   - `agy` exit is not 124/137 (timeout);
   - exactly one `result` event;
   - exactly one `init` event, whose `permission_mode` is `request-review`;
   - `agy` exit 0;
   - `status == "SUCCESS"`;
   - `response` non-empty after trimming;
   - `response` contains a **complete verdict line**: a line that, apart from Markdown emphasis (`*`, `_`) and surrounding whitespace, is exactly `Overall: <APPROVE|REQUEST_CHANGES|COMMENT>`. A substring elsewhere in a line does not count.
9. On success, write the metadata (atomically), run the metadata scan once more (the last check, after every write the runner makes), then print `response` to stdout.

### 7. Role rule

Unchanged. It already names agents by CLI command (`claude`, `codex`, …) and resolves `agy` through rule 2, since every `agy` profile carries identifier keys. The legacy table is frozen and does not need "Antigravity CLI". Keeping the rule byte-identical avoids touching its verbatim homes.

## Error Handling

| Condition | Behaviour |
| --- | --- |
| Unknown or conflicting agent flags | Existing #335 messages (generated id lists now include `agy`) |
| `--ai-profile dual --agy` | Error (Data Flow §1), exit 1 before any file is written |
| Installer unreachable, failing, or hanging (> 600 s) | `[WARN]` + manual hint; `setup_agy` returns 0; `post.sh` continues (NFR-2) |
| No `curl`/`wget` | `[WARN]` + hint; return 0 |
| `setup_agy.sh` missing when `post.sh` runs | The block's `if [[ -f … ]]` guard skips it silently, as for Codex |
| Missing credentials at container start | Nothing checks credentials at start; the guidance is printed, and `post.sh` is unaffected |
| `review-agy.sh` missing (older project not yet refreshed) | Row unavailable; hint "run ./setup.sh --refresh" |
| Probe: not installed / not signed in and no key | Exit 3: the row is unavailable (the shared ladder applies: an explicit `--agy` stops with the row's hint, otherwise resolution falls through); never starts a headless run (avoids the ~61 s hang) |
| Run: timeout (124 or 137), nonzero exit, not exactly one `init` event with `permission_mode` `request-review`, no or several `result` events, non-`SUCCESS` status, empty response, no complete verdict line, unparsable output, or the change scan could not complete | Exit 4: a failed external run, never saved as a review; the shared rule "show error output, then offer the Claude-native fallback" applies |
| Anything changed inside the worktree or its git directories during the run (git fingerprint or ctime scan) | Exit 5: a failed external run, never saved, listing the changes for the user to inspect; never auto-reverted; the same shared rule applies |
| Settings JSON larger than 100 KiB (huge user permission lists) | Exit 4 `settings too large`; the argv limit would fail anyway |
| `--meta-file` is a symlink, not a regular file, in a missing directory, or inside the worktree or its git directories | Exit 2 (usage error) before any run |
| `.agents/mcp_config.json` edited by the user in an `agy` project | Refresh contract: backed up, then replaced (as for `.codex/config.toml`); documented |
| `.agents/mcp_config.json` written by the user in a project that never selected `agy` | Untouched byte-for-byte: `agy` is not enabled (file presence is not evidence), so the row is skipped. No backup, no state entry (§D7 "Agent evidence") |
| `.agents/mcp_config.json` not loaded by `agy` (conflicting docs) | context7 is optional; skills fall back to built-in search (existing MCP fallback rule) |

## Implementation Notes

### D1 — Agent definition and selection (FR-1)

- One row; no other enum site. `agent_definition.bats` row-shape and accessor tests cover it. Update its "unknown id" test, which currently uses `agy` as the example of an unknown id; use `gemini` instead.
- `agent_postsh_marker <id>` prints `# <display> Setup` (`# Codex CLI Setup`, `# Antigravity CLI Setup`; `claude` gives the existing `# Claude Code Setup`). The Codex plugin switches to it (byte-identical marker). `agent_optional_postsh_markers` lists the optional agents' markers. The godot plugin's before-list becomes `$(agent_optional_postsh_markers) "# Claude Code Plugin Setup"`. A godot module added later then lands above every agent CLI block, which is what the issue's implementation approach asks. The `cat >>` language blocks (rust, postgres, …) are append-only today and are not changed (pre-existing #325 behaviour).
- The `dual` guard lives in `agent_selection_resolve` (the single home of selection rules).

### D2 — Flavor template (FR-2, NFR-4)

`templates/agy/plugin.sh` follows the codex plugin's shape. It has a file header comment and `PLUGIN_DIR`. `plugin_name` prints `agy`; `plugin_description` prints "Antigravity CLI integration for primary or review workflows". `plugin_copy` handles `mcp_config.json` and the shared assets. `plugin_post_copy` does the following:

1. Copies `.devcontainer/scripts/*.sh` with `copy_with_confirm` + `make_scripts_executable`.
2. Merges the devcontainer overlay with `merge_devcontainer_json`, into a temp file + `mv`.
3. Adds the post.sh block with `post_sh_add_block`, using the same `${SCRIPT_DIR}` re-derivation as Codex.
4. Calls `ensure_shared_agent_gitignore`, then appends its own gitignore block guarded by `grep -q "^# Antigravity CLI (track workspace MCP config)$"`.

There is no `plugin_dockerfile` (nothing to install as root) and no Claude settings merge (`agy` needs no Claude hooks). All four steps are idempotent; a second `plugin_post_copy` changes nothing.

The post.sh block:

```bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/setup_agy.sh" ]]; then
    source "${SCRIPT_DIR}/setup_agy.sh"
    setup_agy
fi
```

### D3 — Installation and PATH (FR-3, FR-6, NFR-2)

- **Installer source override**: `AGY_INSTALLER_URL` (any URL `curl`/`wget` accept, including `file://` for tests and mirrors). It follows the precedent of `CODEX_NPM_PACKAGE`.
- **No `sudo`**: the target is `$HOME/.local/bin`. `setup_agy` never calls `sudo`, and the installer contains none (verified-by-run).
- **Never runs `agy`**: Tarnished's own code writes nothing under `~/.gemini`. The official installer's final `agy install || true` does create CLI state there (research C9). That is the side effect of the installer FR-3 mandates. It cannot be suppressed: the installer takes no flag to skip that step, and bypassing the installer would contradict FR-3.
- **PATH**: `templates/agy/.devcontainer/devcontainer.json` is a merge overlay containing only `{"remoteEnv": {"PATH": "${containerEnv:PATH}:/home/vscode/.local/bin"}}`. It is merged by `merge_devcontainer_json` (no other template defines `remoteEnv`). Alternatives rejected: editing the core `Dockerfile.dev` (affects every flavor; `plugin_dockerfile` is OS packages only); relying on `agy install` editing a shell profile (not observed, and non-login shells skip it); a mise shim (agy is not a mise tool). The `vscode` user is fixed by core's `remoteUser`. The runner and `setup_agy` also resolve `$HOME/.local/bin/agy` directly, so neither depends on PATH.
- **Rebuilds**: `~/.local/bin/agy` and `~/.gemini` live in the container's home without a volume (settled), so a rebuild reinstalls `agy` in post-create and requires a new sign-in. The guidance says so.
- **With Codex installed**: independent blocks, independent failure handling, fixed order (Data Flow §2). `setup_codex` (npm) and `setup_agy` (curl) share nothing.

### D4 — Assets (FR-4, NFR-1)

`templates/agy/.agents/mcp_config.json`:

```json
{
  "mcpServers": {
    "context7": {
      "command": "npx",
      "args": ["-y", "@upstash/context7-mcp"]
    }
  }
}
```

This matches `.codex/config.toml`'s context7 entry. It contains no model ID.

`execution-agy.md` (shared tree, beside `execution-codex.md`; read when the agent id is `agy`). Content:

- **Tool translation**: Read/Glob/Grep → file reads and code search; Edit/Write → file edit/write tools; Bash → `run_command`; Agent → `invoke_subagent` (built-in `self` for an author or reviewer, `research` for read-only exploration; a subagent starts without the parent's history, inheriting the workspace).
- **Session defaults and roles**: model and reasoning effort are the user's `agy` settings (`/model`, `/effort`); Tarnished pins neither and ships no repository-level `agy` settings. Never pass a Claude or Codex model ID to `agy`. Designer/executor subagents inherit the session model.
- **Skill invocation**: skills under `.agents/skills/` become slash commands `/issue`, `/design`, `/implement`, `/review`, `/pr`, `/flow`; natural-language aliases as for Codex. If a skill is missing, run `/skills reload` or read `.agents/skills/<name>/SKILL.md` directly. The `Ready for /<skill> …` lines use this syntax.
- **erd commands**: read `.tarnished/workflows/erd.local/<command>.md`, else `.tarnished/workflows/erd/<command>.md` (restating `execution.md` for `agy`'s missing Claude slash commands).
- **Review**: as reviewer, `agy` is run by `.claude/scripts/review-agy.sh`. When `agy` drives `/review` itself, it never runs `agy` as its own reviewer.
- **Permissions**: `agy --dangerously-skip-permissions` is the parity of Claude's flag for externally sandboxed devcontainers; never the project default.

The skill descriptions and bodies are unchanged. Their sizes are far below `agy`'s documented limits (research.md, Discovery).

### D5 — Reviewer path (FR-5, NFR-3)

**Prompt delivery.** `-p` cannot carry a review prompt (argv, 128 KiB; C1). The prompt is sent as one stream-json `user` message on stdin: `--input-format stream-json` (verified-by-help) with `--output-format stream-json` (required by it). The message shape is documented-only and guarded by the success predicate.

**Read-only layers.** Layers 1–5 are `agy`'s own permission rules (they prevent). Layers 6–9 are the runner's independent checks (they detect or bound):

| Layer | Mechanism | Guarantee | Evidence |
| --- | --- | --- | --- |
| 1 | Session `permissions.deny`: `write_file(*)`, `command(*)`, `mcp(*)`, `read_url(*)`, `execute_url(*)` | Deny > ask > allow, and deny "applies in every mode": no file write, shell command, MCP tool or web access, whatever the user's saved mode and allow rules. The **only** layer that covers paths outside the worktree and network access | documented-only (unverified, checklist M7) |
| 2 | `agentMode: ""` (default mode) and `toolPermission: "request-review"` | Writes and commands need approval, which a headless run cannot obtain → soft-denied. Prevents the `auto` default of v1.5.7+ | documented-only |
| 3 | `allowNonWorkspaceAccess: false` | No reads or edits outside the worktree | documented-only |
| 4 | `--disable-slash-commands` + `disableSlashCommands` | A prompt line starting with `/` is not expanded into a skill or command | verified-by-help |
| 5 | Never `--dangerously-skip-permissions`; no `--mode`; settings session-only (never saved) | No layer above is disabled; the user's saved settings are untouched | verified-by-help / verified-by-run (session-only) |
| 6 | `init` event check: exactly one, with `permission_mode == "request-review"` | A run that did not start under the requested permission mode (for example, because a session setting was ignored) is a failed run → exit 4 | runner (local); `init` shape documented-only, so a mismatch can only fail a run |
| 7 | Git fingerprint before/after | A change to HEAD, refs, the index, tracked contents, untracked files, or the set of ignored entries → exit 5 | runner (git, local) |
| 8 | Metadata (ctime) scan of the worktree and its git directories (`--absolute-git-dir`, `--git-common-dir`) against a marker created just before the run | Any file or directory whose status-change time is newer than the marker → exit 5. This covers content changes inside already-ignored files, `.git/config` and other git-internal writes, and deletions (through the parent directory's ctime). A scan that cannot complete → exit 4 | runner (local) |
| 9 | Outer `timeout --kill-after=30` (default 1800 s) | A run that hangs (trust prompt, `WAITING`, network) ends and is reported failed (124 or 137) | runner (coreutils) |

The user's saved `allow` / `ask` / `deny` lists are copied into the session object. It is not documented whether a `--settings` `permissions` object replaces or merges with the saved one, so copying keeps the user's own deny rules in force either way. Their allow rules cannot override layer 1.

Rejected mechanisms: **plan mode** only prepends `/plan` and is not enforced. It may also stop for plan-artifact review (`WAITING`). A **custom `.agents/agents/reviewer.md` with a tool allowlist** relies on tool names that the docs spell inconsistently (`write_file` / `write_to_file`), and a wrong name can hang the subagent. It would also be a project file `agy` loads in every session. **`--sandbox`** confines commands but does not deny file edits.

**Fingerprint** (all with `GIT_OPTIONAL_LOCKS=0`, so the check itself writes nothing):

- `git rev-parse HEAD`
- `git for-each-ref --format='%(refname) %(objectname)'`
- `git status --porcelain=v1 -z --untracked-files=all`
- `git diff --binary HEAD` (sha256)
- `git diff --cached --binary` (sha256)
- sha256 of every untracked, non-ignored file
- `git status --porcelain=v1 -z --ignored=traditional --untracked-files=normal`, which lists ignored entries at directory granularity

The fingerprint does not hash the contents of already-ignored paths, because hashing `node_modules`/`target` would be unbounded. The metadata scan (layer 8) covers them by ctime instead.

**What the runner's checks detect, and their limits:**

- **Covered.** Any change inside the reviewed worktree and its git directories is detected, independently of `agy`.
- **Not covered.**
  - Effects outside those trees are not detected: writes to other paths, and network access. They are prevented only by layers 1–3, which are documented-only and unverified until checklist M7 is run.
  - Any other process touching those trees during the run (for example, an editor's git integration) makes the run fail with exit 5. This is a false failure, never a false pass.
  - A process with root privileges could reset ctimes. An unprivileged process cannot.

A detected change is reported, never reverted: reverting could destroy the user's concurrent work.

**Availability probe** (`--probe`; also step 1 of a run):

1. Binary: `command -v agy`, else `$HOME/.local/bin/agy` if executable. Absent → unavailable (`not installed`).
2. `timeout --kill-after=5 20 agy models </dev/null`. A timeout (exit 124 or 137) is reported, and the probe continues with step 3. **Account** when it exits 0, prints non-empty stdout, and the combined output does not match `sign in` (case-insensitive). The text check means the probe does not depend on the unrecorded signed-out exit code.
3. Else, if `GEMINI_API_KEY` is non-empty → **api-key** (the run adds `modelProvider: "gemini"`; verified-by-run that this selects the API within ~1 s).
4. Else unavailable (`not signed in`).

A headless review run is never started without step 2 or 3 succeeding. That avoids the ~61 s OAuth wait (C3).

**Model and effort.** `agy` has no repository-level config, and its result carries no model field. The runner passes neither `--model` nor `--effort` (NFR-1; `agy`'s default applies). It records the saved `model` label as `<label> (configured)` when non-empty, else `default`. Following `execution.md`, unverified settings are labelled as configured, not resolved. Effort is recorded as `inherited`: `agy`'s own session setting applies, the runner does not resolve it (no settings key for effort is documented), and nothing is passed.

**Metadata file.** `--meta-file` must be a regular, non-symlink path outside the worktree and its git directories; otherwise the run fails with exit 2 before anything runs. It is written atomically: a temporary file in the same directory, then `mv -T`, which replaces a destination symlink created later rather than following it.

**Workspace trust.** Tarnished does not pre-set `trustedWorkspaces`. Trusting the reviewed worktree on the user's behalf would load the branch's own workspace customizations, such as hooks, into the reviewer. If `agy` asks for trust in a headless run, the run fails or times out and is reported as failed (checklist M9).

**Fail-safe rule (NFR-3).** For the **result** of a review, every documented-only fact is used only so that its failure causes a reported failure:

- If the input shape is wrong, there is no `SUCCESS` result → exit 4.
- If the permission-mode setting is ignored, the `init` check fails → exit 4.
- If the mode or trust setting is ignored or hangs, the outer timeout applies → exit 4.
- If the response is not a review, the complete-verdict-line check fails → exit 4.
- If a deny rule is ignored and something inside the worktree or its git directories changes, the fingerprint or the metadata scan catches it → exit 5.

For **effects**, the rule is narrower:

- Inside the reviewed worktree and its git directories, every change is detected.
- Outside those trees, writes to other paths and network access are prevented only by `agy`'s documented-only permission rules (layers 1–3), and no runner check backs them up.
- Whether those rules hold is exactly what checklist M7 must establish. Until it is run, that protection is unverified and is documented as such in `docs/setup.md` (§D9).

A review counts only when every check passes. A failed `agy` run is never saved as a review artifact. `/review` handles it with the shared failed-run rule (Data Flow §6).

**Runner location.** The runner is `.claude/scripts/review-agy.sh`, installed in every project with the always-installed Claude assets, refreshed through the existing `.claude/scripts` row, and mirrored by the existing `claude: scripts tree` pair. `/review` runs the copy in the session's project root rather than `ISSUE_WORKTREE/.claude/scripts/`, so a branch under review cannot weaken its own reviewer. It runs as `bash <path>`, so it does not depend on the file mode surviving a refresh.

### D6 — Gitignore (FR-7)

The new marker is `# Antigravity CLI (track workspace MCP config)`. Existing markers are unchanged. The shared `.agents` block still allow-lists only `skills/`. Ordering is guaranteed by calling `ensure_shared_agent_gitignore` before appending. In a project where a user moved blocks around, a later `.agents/*` line would hide the file again; that is user-owned content and is left alone, consistent with the append-only policy.

### D7 — Refresh, manifest, mirrors, updater migration (FR-8, NFR-4)

- **Parity block**: the `agy` row is added in `agents.sh` and `refresh-assets.sh` together (`tests/agent_definition.bats` byte-identity).
- **Derived mandatory rows**: Data Flow §5. Test: every agent destination has a source `templates/<id>/<dst>` in the repository, and the updater's effective default catalog contains it. This replaces the #335 assertion "every agent destination is a default catalog dst", which no longer holds by design. Shared destinations must still be catalog rows.
- **Agent evidence (B1).** The #335 rule "an agent's own destination on disk enables it" is narrowed to the agents that predate identifier keys. Today that is `codex` alone, and the list is frozen. In `refresh-assets.sh :: agent_enabled`, the destination-presence check moves into the existing frozen Codex branch:

  ```
  agent_enabled <id>:
      always agent                                → enabled
      profile ids name <id>                       → enabled   (field by field, 071986d)
      manifest scaffold_options ids name <id>     → enabled
      <id> == codex:
          an owned destination exists on disk     → enabled   (pre-#335 evidence, kept)
          legacy_codex_evidence                   → enabled   (pre-#335 evidence, kept)
      otherwise                                   → disabled
  ```

  The frozen branch sits outside the parity block, next to `legacy_codex_evidence`, which already holds pre-#335 Codex knowledge. The definition block (`destinations` still names `.agents/mcp_config.json`, which the gate and the derived row need) and `agents.sh` are unchanged.

  Why this mechanism:
  - Every project that selects `agy` is scaffolded by #336+ setup, which writes the identifier keys into both the profile and the manifest. Codex needed file evidence only because pre-#335 projects carry no keys, and `agy` has no such legacy.
  - The obvious alternative is to treat a refresh-state baseline as evidence. It was rejected: it adds a new evidence class whose meaning for a deleted file differs from the other classes. It also only helps when the profile is broken **and** the manifest is missing, where the outcome without it is already safe (below).

  **No-agy project with a user-authored `.agents/mcp_config.json`.** The file is kept byte-for-byte on every path:
  - *Container-start refresh, `--refresh`, root `--upgrade`*: all three run the current updater. `agy` is disabled, so the row is skipped: no reconcile, no backup, no state entry.
  - *Manifest `--upgrade`*: the file is in `MANIFEST_EXCLUDE_GLOBS`.
  - *Older updaters*: they have no row for the file.
  - *Setup's own inference* (`--create-manifest`, legacy read-back): it uses only `.codex/config.toml` as file evidence (`setup.sh` lines 1393, 1856) and never a generic agent destination, so it never records `agy` from this file.

  **(a) Workspace.** The profile is the unrendered mirror and there is no manifest, so the workspace updater does not enable `agy` and does not refresh `.agents/mcp_config.json`. That is sufficient. The workspace copy is changed in the same commit as `templates/agy/.agents/mcp_config.json` and is held byte-identical by `verify-mirrors.sh` (CI `asset-parity.yml`), the same way every other workspace mirror is kept current. Container-start refresh is not needed for it.

  **(b) An `agy` project with malformed profile identifier fields or a missing manifest.** Evidence is read field by field (071986d):
  - Any well-formed `installed_agents`, `primary_agent_id` or `review_agent_id` in the profile that names `agy` still enables it, and so does the manifest's `scaffold_options`.
  - If none remains (every profile field malformed or unrendered, and no manifest), `agy` is disabled. The row is skipped: the live `.agents/mcp_config.json` stays as it is, and its refresh-state entry is kept, because `persist_state` re-writes the loaded entries and only an active row's `reconcile_mapping` touches entries of its own mapping. Nothing is deleted or backed up. The file simply stops refreshing until the profile is repaired; the existing "invalid agent profile; preserving installed capabilities" warning tells the user.
  - `.agents/skills` still refreshes, because its presence keeps the shared gate on.

  **(c) Codex is unchanged.** For `codex` the union of evidence is the same set as in #335: ids, manifest ids, an owned destination, and the legacy rules. Its result is identical for every input. `load_agent_evidence` (including the 071986d field-by-field fix) is not modified, and the existing Codex gating tests stay as they are.

  **(d) Scaffold side.** `plugin_copy` writes `.agents/mcp_config.json` only when `agy` is selected, through `copy_with_confirm`. An existing user file therefore gets the usual overwrite confirmation (or the non-interactive default) and is never silently replaced. From then on the project is an `agy` project and the refresh contract applies.

  **`shared_assets_enabled` re-checked.** `agy` adds no new shared evidence. Shared assets are enabled by an enabled reading agent, and `agy` is now enabled only by ids, or by `.agents/skills` existing, which is the unchanged #335 rule. A user's own `.agents/mcp_config.json` does not turn the shared gate on. A user's own `.agents/skills` in a no-agent project behaves exactly as under #335 (and pre-#335, where it was Codex evidence); #336 does not change it.
- **`MANIFEST_EXCLUDE_GLOBS`**: add `.agents/mcp_config.json` (exact file form). The "default managed_paths are excluded from manifest tracking" test is extended to agent destinations.
- **Default `refresh.json` and its workspace mirror**: unchanged (the reason is in Data Flow §5). `execution-agy.md` is covered by the existing `.agents/skills` row and its manifest globs.
- **`verify-mirrors.sh`**: the `.agents` ≡ `templates/codex/.agents` pair becomes `.agents/skills` ≡ `templates/codex/.agents/skills`. New pairs: `.agents/mcp_config.json` ≡ `templates/agy/.agents/mcp_config.json`; `.devcontainer/scripts/setup_agy.sh` ≡ `templates/agy/.devcontainer/scripts/setup_agy.sh`. `review-agy.sh` and `execution-agy.md` are covered by the existing tree pairs.
- **Updater migration**: append to `scripts/lib/refresh-legacy.json :: helper_hashes`:
  `{"commit": "091017ec1220d89c31b22b34c97551577d2879e1", "sha256": "sha256:283e4053a0f37b85ced2ed52e8ab79947c2b786150502c4d2a036735645346a5"}`. These are the bytes of the #335 updater (template and workspace copies are identical). Save them as `tests/fixtures/refresh-assets.pre-336.sh`. Both template and workspace `refresh-assets.sh` change in the same commit.
- **Residual old-updater behaviour**:
  - *#335 updater in an `agy` project.* It does not refresh `mcp_config.json` (it has no row for it), and it refreshes `.agents/skills` correctly: the rendered identifier keys turn its legacy `.agents/skills` → Codex rule off, and the shared gate is on because `.agents/skills` exists. It adds nothing wrong. `--refresh` / root `--upgrade` replace it through the hash above.
  - *Pre-#335 updater.* It would treat `.agents/skills` as Codex evidence and add `.codex/config.toml`, which is the residual already documented for #335. It cannot occur in a project scaffolded by #336 setup, which ships the current updater. It needs a hand-preserved old updater, and it only adds a file. #336 cannot reduce it further; `docs/maintenance.md` names `agy` in that paragraph.
  - *Neither updater installs `.agents/mcp_config.json` into a non-`agy` project*, because the file is not a catalog row.

### D8 — Workspace dogfooding (FR-9)

The workspace gains:

- `.devcontainer/scripts/setup_agy.sh` (mirror);
- the `# Antigravity CLI Setup` block in `.devcontainer/scripts/post.sh`, between the Codex block and the plugin block;
- `remoteEnv.PATH` in `.devcontainer/devcontainer.json`, hand-merged, since the file is not a mirror;
- `.agents/mcp_config.json` (mirror);
- `.agents/skills/flow/references/execution-agy.md` and `.claude/scripts/review-agy.sh`, through the tree mirrors;
- the `agy` gitignore block after the existing `.agents` block.

The workspace profile stays the unrendered template mirror, so the workspace updater does **not** enable `agy` and leaves `.agents/mcp_config.json` alone. That file is kept current by the mirror check instead (§D7 "Agent evidence", point a). `.agents/skills` (including `execution-agy.md`) is refreshed under the shared gate, because the directory exists.

### D9 — Documentation (FR-10)

- **Verification status (N2).** `docs/setup.md`'s Antigravity CLI section carries a "Verification status" note. It lists the manual checklist items (research.md M1–M12) that have not been run against a signed-in CLI, and states that the `agy` reviewer path is not yet verified end to end against a signed-in CLI. The note stays until someone runs those items and the note is updated. The implementation PR states which items were run and which were not.
- `docs/setup.md`: the agent table gains the `agy` row. Add the invocation examples from Data Flow §1 and selection-table rows. Add an "Antigravity CLI" section covering sign-in, the API key, rebuilds, PATH and the installer side effects (C9), `AGY_INSTALLER_URL`, `/issue` … invocation, and `--dangerously-skip-permissions`. Add the install-contract row (`setup_agy`: official installer as `vscode`, post-create) and the reviewer row summary.
- `docs/maintenance.md`: the residual-risk paragraph names the #335 updater hash. Note that `.agents/mcp_config.json` is refreshed like `.codex/config.toml` (backup, then replace).
- `README.md`: name Antigravity CLI among the supported agents.
- Repository `AGENTS.md`:
  - §3: the new gitignore block.
  - §4: `templates/agy/` and `review-agy.sh`.
  - §5: the post.sh order including `# Antigravity CLI Setup`, and derived markers.
  - §6: agent destination rows are derived, not catalog rows.
  - §7: the split `.agents` pair and the new pairs.
- `templates/codex/AGENTS.md`: `.agents/mcp_config.json` among the distributed agent configuration files (new projects only; copy-once).
- `docs/design/shared/*`: regenerated in this design commit.

### Compatibility (NFR-4)

- Existing projects: nothing changes unless `agy` is selected. Profiles and manifests without `agy` read back as before, and no marker string changes.
- An older Tarnished checkout reading a #336 manifest that names `agy` rejects it as invalid scaffold options. That checkout does not know the agent; this is expected forward-incompatibility of old tools and is documented.
- `--create-manifest` infers `installed_agents` from the profile as in #335.

### Edge cases

- `agy` already on PATH from the user's own install elsewhere: `setup_agy` skips. The runner uses whichever `agy` `command -v` finds first.
- `GEMINI_API_KEY` set **and** signed in: the account path wins (the probe tries it first). The key is only a fallback.
- The user's saved settings set `modelProvider: "gemini"` without a key: `agy models` fails fast; the probe reports unavailable unless the key is set.
- A worktree with pre-existing uncommitted changes: the fingerprint compares before and after, so existing dirt is fine.
- Several `result` events (the agent somehow ran several turns): treated as a failure. One message means one turn.
- A developer uses Antigravity on their own in a Claude-only or Codex-only project and writes `.agents/mcp_config.json`: kept byte-for-byte by every maintenance path (§D7 "Agent evidence").
- A project that adds `agy` later by re-running setup with `--agy` over an existing user `.agents/mcp_config.json`: `copy_with_confirm` asks (or applies the non-interactive default). From then on the refresh contract (backup, then replace) applies, as for any distributed agent file.

### Performance

The probe adds one `agy models` call (≤ 20 s cap, plus a 5 s kill grace) per review resolution. The fingerprint hashes tracked diffs and untracked files only. The ctime scan reads metadata, never contents, but it does walk every entry under the worktree and its git directories, including large ignored trees such as `node_modules`. It runs twice per review. `setup_agy` downloads once per container create, and costs nothing when `agy` is present.

## Decisions settled at design review (round 0)

These were open points the issue did not settle, or places where the design departs from its literal wording. The orchestrator accepted all five in the round-0 design review; the issue text of FR-8 is amended to match point 1.

1. **FR-8 "New managed paths are added to `refresh.json`".** `.agents/mcp_config.json` is a managed path, but it is appended in updater code from the agent definition rather than written into the default `refresh.json`. A catalog row would be installed by every already-deployed updater into every project at its next container start. `MANIFEST_EXCLUDE_GLOBS` and the mirrors are updated as FR-8 asks.
2. **FR-6 vs the official installer (C9).** Tarnished writes nothing under `~/.gemini`, but the official installer runs `agy install`, which creates CLI state there. Honouring both FR-3 ("official installer") and the letter of FR-6 is impossible. The design keeps the official installer and documents the side effect.
3. **`--ai-profile dual --agy` is rejected.** This follows from settled decision 2 and the role rule's `dual` clause.
4. **The reviewer runner is a script under `.claude/scripts/`**, not an inline recipe, so the fail-safe logic is testable and reachable from every session.
5. **`execution-agy.md` lives in the shared tree** and refreshes under the shared gate, not under an `agy`-only gate: a separate row would overlap `.agents/skills`, which `valid_catalog` rejects.
