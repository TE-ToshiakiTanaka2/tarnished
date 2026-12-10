# API Specification: #336 Add Antigravity CLI (agy) flavor as primary agent and external reviewer

## Endpoints / Functions (delta)

### `setup.sh` options

| Option | Status | Behaviour |
| --- | --- | --- |
| `--agy` | new (generated from the definition) | Install Antigravity CLI. It changes roles only through the default reviewer |
| `--primary agy` | new value | `agy` drives the lifecycle; implies installation |
| `--reviewer agy` | new value | `agy` is the configured external reviewer; implies installation |
| `--ai-profile dual` + `--agy` | new error | `dual is a legacy profile for Claude Code + Codex CLI and cannot install Antigravity CLI; use --primary/--reviewer instead`, exit 1 |

The help "Available Agents" section and the interactive prompt list `agy` automatically.

### `scripts/lib/agents.sh`

| Function | Signature | Output | Errors |
| --- | --- | --- | --- |
| `agent_postsh_marker` | `agent_postsh_marker <id>` | `# <display> Setup` (for example `# Antigravity CLI Setup`) | return 1 for an unknown id |
| `agent_optional_postsh_markers` | `agent_optional_postsh_markers` | One marker per optional agent, one per line, definition order | — |
| `agent_selection_resolve` | unchanged | unchanged | new: `dual` combined with an `--install` of an agent outside `{always agents, codex}` → `print_error`, return 1 |

Definition row:

```
agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json
```

### `templates/agy/plugin.sh`

| Function | Behaviour |
| --- | --- |
| `plugin_name` | prints `agy` |
| `plugin_description` | prints `Antigravity CLI integration for primary or review workflows` |
| `plugin_copy <target_dir>` | `copy_with_confirm templates/agy/.agents/mcp_config.json → <target>/.agents/mcp_config.json`; `install_shared_agent_assets <target> agy <templates_root>` |
| `plugin_post_copy <target_dir>` | (1) copy `.devcontainer/scripts/*.sh` with `copy_with_confirm`, then `make_scripts_executable`. (2) `merge_devcontainer_json` the overlay into `<target>/.devcontainer/devcontainer.json` (temp file + `mv`) when the target exists. (3) `post_sh_add_block <post.sh> "$(agent_postsh_marker agy)" "# Claude Code Plugin Setup"`. (4) `ensure_shared_agent_gitignore <target> agy`, then append the `agy` gitignore block once |

### `setup_agy` (`.devcontainer/scripts/setup_agy.sh`, sourced into `post.sh`)

```
setup_agy            # no arguments; always returns 0
```

| Input | Default | Meaning |
| --- | --- | --- |
| `AGY_INSTALLER_URL` (env) | `https://antigravity.google/cli/install.sh` | Installer source; any `curl`/`wget` URL, including `file://` |
| `HOME` (env) | — | Install target `$HOME/.local/bin/agy` |

### `.claude/scripts/review-agy.sh`

```
bash .claude/scripts/review-agy.sh --probe
bash .claude/scripts/review-agy.sh --worktree <dir> --prompt-file <file> \
     [--meta-file <file>] [--timeout <seconds>]
```

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--probe` | — | — | Availability check only; no review run |
| `--worktree` | run | — | Git worktree to review; `agy` runs with it as the working directory |
| `--prompt-file` | run | — | Complete review prompt (any size) |
| `--meta-file` | no | none | Write the metadata JSON here. It must be a regular, non-symlink path whose directory exists, outside the worktree and its git directories (else exit 2). It is written atomically (temporary file in the same directory, then `mv -T`) |
| `--timeout` | no | `1800` | Outer wall-clock limit in seconds |

The exact `agy` invocation built by the runner:

```bash
cd "$worktree" && timeout --kill-after=30 "$timeout_s" "$agy_bin" \
    --input-format stream-json --output-format stream-json \
    --disable-slash-commands --settings "$settings_json" \
    < "$input_ndjson" > "$stdout_file" 2> "$stderr_file"
```

The runner never passes `-p`, `--mode`, `--model`, `--effort`, `--sandbox`, `--add-dir`, `--agent`, or `--dangerously-skip-permissions`.

### `/review` (`.claude/skills/review/SKILL.md`)

- `argument-hint`: `"[target_branch] [--codex|--agy|--claude|--builtin]"`.
- Usage gains `/review --agy  # force Antigravity CLI reviewer`.
- The reviewer table gains the `agy` row between `codex` and `claude` (design.md Data Flow §6).
- New **Phase 3D: Review via Antigravity CLI**:
  1. Collect commits and diff as in Phase 3A.
  2. Write the Review Prompt Template, with criteria inline, to a `mktemp` file outside the worktree.
  3. Run `bash <project root>/.claude/scripts/review-agy.sh --worktree "$ISSUE_WORKTREE" --prompt-file … --meta-file …`.
  4. Exit 0 → stdout is the review output; the label comes from the meta file. Exit 4/5 → a failed external run, never saved as a review.
  5. The phase states the guarantee exactly. The runner detects any change inside the reviewed worktree and its git directories. Effects outside them (other paths, network) are prevented only by `agy`'s own permission rules, which are unverified (checklist M7).
  6. The prompt's last line asks for the verdict on its own line (`**Overall**: APPROVE, REQUEST_CHANGES or COMMENT`), matching the complete-verdict-line check.
- Rung 3 text: "From a Claude Code session this is `codex` (Phase 3A), else `agy` (Phase 3D)".
- The four rungs and the "External reviewer execution fails" rule are unchanged and shared by every row. Error Handling gains only:
  - the `agy` install and sign-in hint for an explicit flag, parallel to the Codex lines;
  - one sentence: "For the `agy` row, a run that fails the success predicate or the worktree check (runner exit 4 or 5) is a failed run and is never saved as a review."

### `.agents/skills/review/SKILL.md`

Step 4 gains one sentence: "For the `agy` row, run `bash .claude/scripts/review-agy.sh` as the table's Phase 3D describes; a nonzero exit is a failed review, never a result."

## Input/Output Schemas

### Input

**Stdin line sent to `agy`** (exactly one line, built with `jq -nc --rawfile p "$prompt_file" '{event:"user",message:{content:$p}}'`):

```json
{"event":"user","message":{"content":"<entire review prompt>"}}
```

**Session settings** (`--settings`, inline): see design.md "Type Definitions". It is built as:

```bash
jq -nc --argjson user "$user_settings_or_empty_object" --arg provider "$provider" '
  ($user.permissions // {}) as $p |
  {
    agentMode: "",
    toolPermission: "request-review",
    allowNonWorkspaceAccess: false,
    artifactReviewPolicy: "always-proceed",
    disableSlashCommands: true,
    permissions: {
      allow: ($p.allow // [] | map(strings)),
      ask:   ($p.ask   // [] | map(strings)),
      deny:  (($p.deny // [] | map(strings)) +
              ["write_file(*)", "command(*)", "mcp(*)", "read_url(*)", "execute_url(*)"] | unique)
    }
  } + (if $provider == "gemini" then {modelProvider: "gemini"} else {} end)'
```

`$user_settings_or_empty_object` is `~/.gemini/antigravity-cli/settings.json` when it parses as a JSON object, else `{}`. The file is only read.

**`setup_agy` installer**: downloaded to `$(mktemp)` and run as `timeout --kill-after=30 600 bash <file>` with no arguments. Exits 124 and 137 both count as a timeout. **Probe**: `timeout --kill-after=5 20 agy models`; 124 and 137 likewise.

### Output

**`review-agy.sh` exit codes**

| Code | Meaning | stdout | stderr |
| --- | --- | --- | --- |
| 0 | Probe: available. Run: review succeeded | probe: `auth=<account\|api-key>`; run: the review `response` | diagnostics |
| 2 | Usage error (unknown or missing option, unreadable prompt file, worktree not a git worktree, invalid `--meta-file`) | — | message |
| 3 | Unavailable: not installed, not signed in and no `GEMINI_API_KEY`, or `jq`/`git`/`timeout`/`sha256sum`/`find` missing | — | reason + install / sign-in hint |
| 4 | Run failed: timeout (124 or 137), nonzero `agy` exit, not exactly one `init` event with `permission_mode` `request-review`, not exactly one `result` event, `status != SUCCESS`, empty response, no complete verdict line, unparsable output, settings > 100 KiB, or the change scan could not complete | — | reason, `error` field, last 40 stderr lines |
| 5 | Something changed inside the reviewed worktree or its git directories during the run (git fingerprint or ctime scan) | — | `worktree changed during the review run` + the changed paths (first 20) / differing fingerprint entries |

**Success predicate** (exit 0 requires every item):

```
no path under the worktree or its git directories has ctime newer than the marker
  && fingerprint_after == fingerprint_before
  && agy_exit not in {124, 137}
  && count(stdout events where .event == "result") == 1
  && count(stdout events where .event == "init") == 1
  && init.permission_mode == "request-review"
  && agy_exit == 0
  && result.status == "SUCCESS"
  && result.response contains a non-whitespace character
  && some line of result.response matches
       ^\s*[*_]*\s*Overall\s*[*_]*\s*:\s*[*_]*\s*(APPROVE|REQUEST_CHANGES|COMMENT)\s*[*_]*\s*$
```

The verdict check is a **complete line**: apart from Markdown emphasis and whitespace, the line is exactly `Overall: <value>`. A substring elsewhere in a line does not count. Lines on stdout that are not JSON are ignored when counting events. The change check runs first, so a change means exit 5 whatever the run reported. A scan that cannot complete means exit 4. After the metadata is written, the scan runs once more as the last check.

**Metadata JSON** (`--meta-file`):

```json
{"reviewer":"agy","auth":"account","model":"default","effort":"inherited",
 "status":"SUCCESS","conversation_id":"…","worktree_unchanged":true}
```

**Artifact label** in `docs/review/#N/review.md`:

```
Antigravity CLI (model: <label> (configured) | default, reasoning effort: inherited)
```

**`setup_agy` log lines**

| Situation | Output (to stdout, `[WARN]` prefix for failures) |
| --- | --- |
| Already installed | `  - Antigravity CLI already installed: <path>` + guidance |
| Installed | `  - Antigravity CLI installed: <path>` + guidance (+ PATH note) |
| No `curl`/`wget` | `  [WARN] Neither curl nor wget found. Skipping Antigravity CLI installation.` + manual hint |
| Download failed | `  [WARN] Could not download the Antigravity CLI installer from <url>` + manual hint |
| Installer failed | `  [WARN] The Antigravity CLI installer failed (exit <n>)` + manual hint |
| Installer timed out (124 or 137) | `  [WARN] The Antigravity CLI installer did not finish within <n>s` + manual hint |
| No `timeout` | `  [WARN] timeout not found. Skipping Antigravity CLI installation.` + manual hint |
| Binary missing after install | `  [WARN] agy was not found at <path> after installation` + manual hint |

The manual hint is `  Install manually later: curl -fsSL https://antigravity.google/cli/install.sh | bash`.

**Generated files**

| Path | Content |
| --- | --- |
| `<target>/.agents/mcp_config.json` | `{"mcpServers":{"context7":{"command":"npx","args":["-y","@upstash/context7-mcp"]}}}` (pretty-printed) |
| `<target>/.devcontainer/devcontainer.json` | gains `"remoteEnv": {"PATH": "${containerEnv:PATH}:/home/vscode/.local/bin"}` |
| `<target>/.devcontainer/scripts/setup_agy.sh` | helper |
| `<target>/.devcontainer/scripts/post.sh` | `# Antigravity CLI Setup` block before `# Claude Code Plugin Setup` |
| `<target>/.gitignore` | `# Antigravity CLI (track workspace MCP config)` + `!.agents/mcp_config.json`, after the shared `.agents` block |
| `<target>/.tarnished/agent-profile.json` | ids include `agy` per the selection |
| `.tarnished-manifest.json :: scaffold_options` | `installed_agents` / `primary_agent_id` / `review_agent_id` include `agy` per the selection; `.agents/mcp_config.json` is not hash-tracked |

**Refresh effective default catalog** (updater-internal; not written anywhere): the upstream catalog, then `.claude/settings.json`, then one row per agent destination, `templates/<id>/<dst> → <dst>`, each deduplicated against existing rows.

**Refresh agent evidence** (`refresh-assets.sh :: agent_enabled <id>`, changed): an agent is enabled by any of the following.

- It is an `always` agent.
- Its id appears in profile `installed_agents` / `primary_agent_id` / `review_agent_id`, each field read on its own.
- Its id appears in the same manifest `scaffold_options` keys.
- For `codex` only (frozen, pre-identifier-key evidence): an owned destination on disk, or `legacy_codex_evidence`.

`agy` and any later agent are enabled by identifiers only. The parity block and `agents.sh` are unchanged by this rule.

## Error Handling

| Code / condition | Surface | Text / behaviour |
| --- | --- | --- |
| Unknown agent | `setup.sh` | unchanged #335 messages; valid lists include `agy` |
| `dual` + `agy` install | `setup.sh` | error above, exit 1 |
| Installer failure | `post.sh` | `[WARN]` lines above; `setup_agy` returns 0 |
| Probe exit 3 (row unavailable) | `/review` | The shared ladder rules, as for every row. An explicit `--agy` stops with the row's unavailable hint (install command, or `agy` sign-in / `GEMINI_API_KEY`). A configured or table-order `agy` is not used, and resolution falls through the ladder |
| Runner exit 4 | `/review` | A failed external run. The shared rule applies ("show error output, then offer the Claude-native fallback"; the `.agents` projection offers its fresh-context fallback). Never saved as a review |
| Runner exit 5 | `/review` | A failed external run, as for exit 4. The error output additionally says "Antigravity CLI changed the worktree during review; inspect `git status` and the listed paths before continuing". Never saved as a review; nothing is reverted |
| Runner missing | `/review` | Row unavailable (same ladder rules); its hint is "`.claude/scripts/review-agy.sh` not found; run ./setup.sh --refresh" |
| Refresh: `mcp_config.json` edited, `agy` enabled by ids | updater | backup + replace (existing contract) |
| Refresh: `mcp_config.json` present, `agy` not named by profile/manifest ids | updater | row skipped: file byte-for-byte unchanged, no backup, no state entry |
