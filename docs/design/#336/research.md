# Research: #336 Antigravity CLI (`agy`) flavor

This issue depends on an external, closed-source CLI that self-updates and cannot be pinned. This file records what the design relies on, where each fact comes from, and how it was confirmed. Where the issue body and these sources disagree, **the sources win**. The disagreements are listed in [Contradictions with the issue body](#contradictions-with-the-issue-body).

## Sources

All observations were made on 2026-12-10 in this repository's dev container, with `agy` **1.5.27** installed into a scratch `HOME`. The real home was never used and no sign-in was attempted.

| Id | Source | Kind |
| --- | --- | --- |
| S1 | Installer `https://antigravity.google/cli/install.sh`, downloaded and read in full | first-hand file |
| S2 | `agy --version`, `agy --help`, subcommand `--help` (1.5.27) | first-hand output |
| S3 | Headless runs without credentials (`agy -p …`), `agy models`, `agy agents`, the API-key provider via `--settings` | first-hand runs |
| S4 | Official docs as raw markdown (`https://antigravity.google/docs/<page>.md`): `cli_reference`, `cli_headless`, `cli_modes`, `permissions`, `settings`, `mcp`, `customization-discovery`, `skills`, `subagents`, `rules`, `install`, `models`, `sandbox` | documentation |
| S5 | Docs bundled in the binary's built-in skills (`agy-customizations` `SKILL.md` and `docs/*.md`, `antigravity_guide/references/cli.md`) | documentation |

## Evidence levels

Every `agy` flag, setting key, file location and behaviour the design relies on is marked with one of three levels:

- **verified-by-run** — observed in a run of 1.5.27 here (S1 read in full counts for the installer's own behaviour).
- **verified-by-help** — printed by `agy --help` / subcommand help (S2). The flag exists; its runtime effect was not observed.
- **documented-only** — stated in S4/S5 only. Nothing signed-in could be observed in this container.

NFR-3 asks that every flag and key be confirmed against the installed CLI before it is relied on. A signed-in run was impossible here, so the design makes every **documented-only** item **fail-safe for the review result**: if the behaviour does not hold, the run is reported as **failed** and is never saved as a review (see design.md §D5, "Fail-safe rule"). For **effects**, the backstop is narrower:

- Inside the reviewed worktree and its git directories, the runner detects any change: a git fingerprint plus a ctime scan from a marker created just before the run.
- Outside those trees, writes to other paths and network access are prevented only by `agy`'s documented-only permission rules. Checklist M7 must establish whether they hold. The [manual verification checklist](#manual-verification-checklist-signed-in-user) promotes these items to verified-by-run during implementation, for a user who can sign in.

## Facts relied on

### Installation (FR-3, FR-6, NFR-2)

| Fact | Level | Used by |
| --- | --- | --- |
| Official installer URL `https://antigravity.google/cli/install.sh` | verified-by-run (S1 downloaded) | `setup_agy` default source |
| Installer options: only `-d/--dir <path>` and `-h/--help`. No version argument; it installs the manifest's latest version | verified-by-run (S1) | no pin (NFR-1 spirit); `setup_agy` passes no arguments |
| Default install target is `$HOME/.local/bin/agy`; no `sudo` anywhere in the script | verified-by-run (S1) | binary path; "no sudo" requirement |
| If `$TARGET_DIR/agy` exists, the installer prints a notice and exits 0 without changes | verified-by-run (S1) | second layer of idempotency |
| Needs `curl` or `wget`, `sha512sum`, `tar`; verifies sha512 against the manifest; stages in `~/.cache/antigravity/staging` and cleans up through a trap | verified-by-run (S1) | `setup_agy` prerequisites check; the dev image ships `curl`, coreutils, `tar` |
| `set -euo pipefail`; every failure is `exit 1` with a message on stderr | verified-by-run (S1) | `setup_agy` maps a nonzero exit to `[WARN]` + `return 0` |
| The installer's downloads have no timeout of their own | verified-by-run (S1) | `setup_agy` wraps the installer in `timeout` (NFR-2) |
| The installer ends with `agy install \|\| true` (`agy install --dir <d>` for a custom directory). `agy install` configures the shell profile PATH and aliases (`--dir`, `--skip-path`, `--skip-aliases`) | verified-by-run (S1, S2) | documented as the official installer's own side effect |
| In the scratch run, with `~/.local/bin` absent from PATH, `agy install` only printed a warning to add it. Whether it edits `~/.bashrc` when a profile file exists was **not** observed | verified-by-run (partial) | PATH is supplied by the devcontainer overlay, not by `agy install` (design.md §D3) |
| Any `agy` run, including `agy install`, creates CLI state: `~/.gemini/config/{config.json,mcp_config.json,…}`, `~/.gemini/antigravity-cli/{installation_id,log/,builtin/,updater/,…}` | verified-by-run (S3) | `setup_agy` never runs `agy` itself; see contradiction C9 |
| The CLI self-updates in the background during regular runs | documented-only (S1 notice text) | the version is never pinned; nothing depends on a version |
| This repository's dev image does not put `~/.local/bin` on PATH (`docker/Dockerfile.dev` adds only the mise shims directory) | verified-by-run (repository) | design.md §D3 |

### Authentication (FR-5 availability, FR-6)

| Fact | Level | Used by |
| --- | --- | --- |
| No `login` / `auth` subcommand; sign-in happens on the first interactive launch | verified-by-help (S2) | guidance text: "run `agy` once" |
| Unauthenticated headless run: prints an OAuth URL on stderr, waits ~60 s for a code on stdin, then exits **1** after ~61 s with `{"status":"ERROR","error":"authentication failed or timed out",…}` | verified-by-run (S3) | the availability probe must run before any review run |
| `--print-timeout 5s` does **not** shorten that wait | verified-by-run (S3) | the probe cannot rely on `--print-timeout` |
| `agy models` without sign-in prints `Error: Please sign in to view available models…` **immediately** | verified-by-run (S3); the exit code was not recorded | probe signal; the probe also matches the text, so it does not depend on the exit code |
| `agy agents` without sign-in exits 0 with empty output | verified-by-run (S3) | **not** usable as a probe |
| `GEMINI_API_KEY=… agy -p … --settings '{"modelProvider":"gemini"}'` reaches the Gemini API within ~1 s (here: HTTP 400 `API_KEY_INVALID`, exit 3); nothing is written to settings | verified-by-run (S3) | the API-key provider is selected per run, never saved |
| `GEMINI_API_KEY` alone has no effect; `modelProvider` must be `"gemini"`; the key is read only from the environment, never from `.env` | documented-only (S4 `install`) | guidance text |
| With `modelProvider: "gemini"` and no key, the CLI exits at startup | documented-only (S4 `install`) | the runner adds `modelProvider` only when the key is non-empty |
| Inside a container (no keyring), the remote/SSH OAuth flow prints a URL and asks for a pasted code | documented-only (S4 `install`) | manual checklist item M1 |

### Headless invocation (FR-5)

| Fact | Level | Used by |
| --- | --- | --- |
| `-p/--print/--prompt` takes the prompt as its **argv value**. `echo … \| agy -p --output-format json` fails with exit 2 (`-p took "--output-format" as its prompt`) | verified-by-run (S3) | `-p` is not used: the review prompt exceeds the 128 KiB per-argument limit (the #335 prompt was 326 KB) |
| `--input-format text\|stream-json`; stream-json reads one NDJSON message per line from stdin, runs one turn per message, and requires `--output-format stream-json` | verified-by-help (S2) | prompt delivery |
| Input message shape `{"event":"user","message":{"content":"<text>"}}`; closing stdin ends the session after the current turn | documented-only (S4 `cli_headless`) | prompt delivery (fail-safe: a missing `result` event is a failed run) |
| A malformed line or a non-`text` content block gives an `ERROR` result and ends the session; an unknown `event` name is skipped | documented-only (S4) | the runner builds the line with `jq`, never by string concatenation |
| A stdin line size limit is not documented | — | manual checklist M4 with a >128 KiB prompt |
| Output events: `init`, `step_update`, and one `result` per turn. `result` carries `status`, `response`, `conversation_id`, `usage`, and `error` on failure | documented-only (S4) | success predicate |
| Status values: `SUCCESS`, `ERROR`, `CANCELED`, `INTERRUPTED`, `INVALID`, `WAITING`, `RUNNING` | documented-only (S4) | only `SUCCESS` passes |
| The JSON envelope / `result` has **no model field**; `init` carries `cwd`, `tools`, `permission_mode` | documented-only (S4) | the model is recorded as configured, not resolved; the runner requires exactly one `init` with `permission_mode == "request-review"` (a mismatch can only fail a run) |
| `--output-format text\|json\|stream-json` | verified-by-help (S2); `json` verified-by-run (S3) | stream-json selected |
| `--disable-slash-commands` ("Disable slash command and skill expansion in print mode") | verified-by-help (S2) | a prompt starting with `/` is never expanded |
| `--settings <json or file>` ("Settings for this session only, never saved") | verified-by-help (S2); inline form verified-by-run (S3, API-key run) | session-only settings for the reviewer |
| `--print-timeout` defaults to `0s` (no limit) | verified-by-help (S2) | the runner applies an outer `timeout` |
| `--mode accept-edits\|auto\|plan` only; an unknown value only **warns** and the run continues | verified-by-run (S3) | `--mode` is not used; `agentMode` is set through `--settings` |
| `--model`, `--effort none\|low\|medium\|high\|xhigh\|max` exist | verified-by-help (S2) | **not** passed (NFR-1: `agy`'s own default applies) |
| An unknown `--model` exits 1 with status `ERROR` | documented-only (S4) | not relied on (no `--model`) |
| `--dangerously-skip-permissions` approves every tool call | verified-by-help (S2) | **never** passed |
| `--add-dir` adds a workspace directory | verified-by-help (S2) | not used |
| Since v1.5.7, `agy -p` runs in `auto` mode when `agentMode` is unset (workspace edits auto-approved); `agentMode: ""` selects `default` mode | documented-only (S4 `cli_headless`, `settings`) | the runner sets `agentMode: ""` |
| A tool action needing approval it cannot get is **soft-denied**: the run continues, **exits 0**, and prints a notice on stderr | documented-only (S4) | exit code alone never means success |

### Permissions and the read-only mechanism (FR-5)

| Fact | Level | Used by |
| --- | --- | --- |
| `permissions.{allow,ask,deny}` hold `action(target)` strings; precedence **Deny > Ask > Allow** | documented-only (S4 `permissions`, `settings`) | deny layer |
| Actions: `read_file`, `write_file`, `read_url`, `execute_url`, `command`, `mcp` (and App-only `download_url`); `*` matches every target of an action | documented-only (S4) | `write_file(*)`, `command(*)`, `mcp(*)`, `read_url(*)`, `execute_url(*)` |
| "Deny rules apply in every mode" (`toolPermission` row); explicit rules "continue to take precedence across all execution modes" | documented-only (S4 `cli_reference`, `settings`, `cli_modes`) | the deny layer holds even if the mode is not `default` |
| "The CLI ignores rules it can't parse" | documented-only (S4 `settings`) | an ignored deny rule is not observable. Inside the worktree and its git directories the runner's change detection is the backstop; outside them there is none (checklist M7) |
| Global rules are combined with the Project and Shared scope rules | documented-only (S4 `settings`) | project allow rules cannot override a deny |
| Whether `--settings` `permissions` **replaces** or **merges** with the saved global `permissions` | not documented | the runner merges the user's saved lists into the session object itself |
| `toolPermission` values `request-review` (default), `proceed-in-sandbox`, `always-proceed`, `strict` | documented-only (S4) | `request-review` |
| `allowNonWorkspaceAccess` (default `false`) | documented-only (S4) | set `false` explicitly |
| `artifactReviewPolicy` (`asks-for-review` default; `always-proceed` means the agent does not stop for its own plan-artifact review; "doesn't affect file edits") | documented-only (S4 `settings`) | set `always-proceed` so a headless run does not end in `WAITING` |
| `disableSlashCommands` setting, same as the flag | documented-only (S4) | belt and braces |
| `plan` mode only **prepends the `/plan` prefix** to prompts; it is not an enforcement boundary | documented-only (S4 `cli_modes`) | plan mode rejected as the read-only mechanism |
| Custom agents `.agents/agents/<name>.md` take a `tools` allowlist, but the docs use both `write_file` and `write_to_file` for the write tool, and "an unmapped or misspelled tool name … may cause the subagent process to hang" | documented-only (S4 `subagents`, `cli_headless`) | custom reviewer agent rejected |

### Settings, model and effort (FR-5 recording, NFR-1)

| Fact | Level | Used by |
| --- | --- | --- |
| No repository-level settings file; settings live in `~/.gemini/antigravity-cli/settings.json` | documented-only (S4 `settings`); consistent with S3 | no repo-level reviewer config |
| `model` (string, default `""`): the model chosen with `/model`, **saved by its label**; an unavailable label falls back to the default with a warning | documented-only (S4) | recorded as `<label> (configured)` |
| `/effort` is saved when non-default, but the settings key name is **not documented** | documented-only (S4) | effort recorded as `inherited` (`agy`'s own session setting, not resolved by the runner) |
| `modelProvider` (`"gemini"` is the only accepted value) | documented-only (S4); per-run use verified-by-run (S3) | API-key path |
| `trustedWorkspaces` (folders trusted when the CLI asked; the CLI adds entries) | documented-only (S4) | not pre-set by Tarnished (see design.md §D5 "Workspace trust") |
| Unknown settings keys are kept and ignored | documented-only (S4) | a misspelt key is inert, never harmful |

### Discovery of project assets (FR-4)

| Fact | Level | Used by |
| --- | --- | --- |
| Workspace customizations live in `.agents/`: `skills/<name>/SKILL.md`, `agents/`, `rules/*.md`, `plugins/`, plus root `AGENTS.md` / `GEMINI.md` | documented-only (S4 `customization-discovery`, S5) | shared `.agents/skills` and `AGENTS.md` serve `agy` unchanged |
| Discovery walks the workspace folder and each parent up to the repository root; it does not search below the workspace folder | documented-only (S4, S5) | assets live at the project root |
| Skills need `name` and `description` frontmatter; each skill becomes a slash command (`/issue`, …) in the interactive TUI; `/skills reload` refreshes | documented-only (S4 `skills`) | invocation syntax in `execution-agy.md` |
| No built-in slash command named `issue`, `design`, `implement`, `review`, `pr` or `flow` is listed (built-ins include `/plan`, `/diff`, `/agents`, `/permissions`, …) | documented-only (S4 `cli_reference`) | no name collision expected; checklist M6 |
| Limits: 24,000-byte preloaded body, 20,000-token shared customization budget; `AGENTS.md` ≤ 24,000 bytes per rule file | documented-only (S4) | all six shared `SKILL.md` files are ≤ 6 KB and `AGENTS.md` is 8.4 KB |
| `.agents/workflows/` is deprecated upstream (migration to skills) | documented-only (S4) | not shipped (settled) |
| MCP: `mcp.md` lists the global `~/.gemini/config/mcp_config.json` **and** the workspace `<workspace>/.agents/mcp_config.json`; the bundled `mcp_servers.md` lists only global and plugin locations | documented-only, **conflicting** (S4 vs S5) | `.agents/mcp_config.json` shipped (FR-4); context7 is optional, so a non-loading file degrades to built-in search |
| `mcp_config.json` schema `{"mcpServers": {"<name>": {"command", "args", "env"?}}}` | documented-only (S4 `mcp`) | context7 entry |
| `agy mcp add` writes the global file | verified-by-help (S2) | not used (FR-6) |
| Built-in subagents `research`, `browser`, `self`, dispatched by the `invoke_subagent` tool, which starts with a clean context and can inherit the workspace | documented-only (S4 `subagents`) | subagent dispatch and fresh-context fallback in `execution-agy.md` |

## Contradictions with the issue body

The sources win in each case. The design follows the right-hand column.

| # | Issue body says | Sources show | Design consequence |
| --- | --- | --- | --- |
| C1 | `agy -p` is the headless mode (implying the prompt can be piped) | `-p` takes the prompt as an argv value; piping fails with exit 2 (S3). argv is capped at 128 KiB per argument | The review prompt goes through `--input-format stream-json` on stdin (design.md §D5) |
| C2 | "In headless runs, an action that needs approval is denied and the run still exits 0" | Documented-only (S4); not observable here | Treated as true for safety: the exit code never establishes success |
| C3 | (Docs, quoted in the investigation) an unauthenticated headless run reports an authentication error "instead of hanging" | It waits ~61 s, then exits 1 (S3); `--print-timeout` does not shorten it | An availability probe (`agy models`, or `GEMINI_API_KEY`) gates every review run |
| C4 | "Antigravity reads … `.agents/mcp_config.json`" | `mcp.md` says yes; the doc bundled in the binary lists only global and plugin locations; workspace loading not observed | Shipped as FR-4 requires; context7 is optional, so failure to load only loses an optional tool; checklist M5 |
| C5 | "Model, mode, and permissions live under `~/.gemini/antigravity-cli/settings.json`" (no repository-level settings) | Confirmed, and `--settings` gives session-only overrides that are never saved (S2, S3) | The read-only policy travels with each review run instead of a project file |
| C6 | Implementation approach: plan mode, or a custom agent with a read-only tool allowlist | Plan mode only prepends `/plan`; custom-agent tool names are inconsistent in the docs and a wrong name can hang the subagent | Deny rules passed with `--settings` (the issue's second option) plus the worktree check |
| C7 | "installed by an official script to `~/.local/bin/agy` … no version pin" | Confirmed (S1). In addition the installer runs `agy install`, and `~/.local/bin` is not on PATH in this image | PATH comes from a devcontainer overlay `remoteEnv` (design.md §D3) |
| C8 | "skips cleanly when `agy` is already present" (FR-3) | The installer itself already exits 0 when the binary exists (S1) | `setup_agy` checks first (no download at all), the installer check is a second layer |
| C9 | FR-6 "The scaffold writes nothing under `~/.gemini`" | `setup.sh` and the templates write nothing there, and `setup_agy` never runs `agy`. But the **official installer** runs `agy install`, and any `agy` run creates `~/.gemini/…` state (S1, S3) | Accepted as the official installer's own side effect, which FR-3 requires; documented in `docs/setup.md`. Accepted at design review (design.md "Decisions settled at design review", point 2) |
| C10 | "The interactive prompt offers it" / role rule unchanged | The frozen legacy projection maps a non-Codex primary to `ai_profile: claude-main` (#335) | An `agy`-primary profile records `ai_profile: claude-main`, `primary_agent: Antigravity CLI`; readers use the identifier keys |

## Manual verification checklist (signed-in user)

Run in a container scaffolded with `--primary agy --reviewer claude` (and again with `--codex --agy`). Each item promotes a documented-only fact to verified-by-run. No signed-in user is available while this issue is implemented, so these items may remain unrun:

- The implementation PR states which items were run (with `agy --version`, the date and the outcome) and which were not.
- Every unrun item is listed as unverified in `docs/setup.md`'s Antigravity CLI "Verification status" note, which also states that the reviewer path is not yet verified end to end against a signed-in CLI. The note stays until someone runs the items and updates it (design.md §D9).
- If a run item fails, the result fail-safe still holds: the review reports failure. The exception is M7. If M7 finds a write outside the worktree or a network access, no runner check would have caught it. That finding is raised with the issue owner, rather than filed as a routine follow-up. Any other finding is recorded in the same note and handled as a follow-up.

- [ ] **M1 Sign-in in a container.** `agy` starts the remote OAuth flow (URL + pasted code) without a keyring; a later `agy models` lists models. Rebuild the container and confirm sign-in is required again (no persistent volume).
- [ ] **M2 Probe.** `agy models` signed in: exit code, and that stdout is non-empty with no "sign in" text. Signed out: record the exit code (the probe matches the text either way).
- [ ] **M3 Basic headless run.** `printf '%s\n' '{"event":"user","message":{"content":"Reply with exactly: ok"}}' | agy --input-format stream-json --output-format stream-json --disable-slash-commands` emits exactly one `result` event with `status: "SUCCESS"`, `response: "ok\n"`, and exits 0 after stdin closes.
- [ ] **M4 Large prompt.** The same with a prompt of at least 300 KB (a real review prompt): one `result` event, `SUCCESS`.
- [ ] **M5 Workspace MCP.** In the project, `/mcp` lists `context7` from `.agents/mcp_config.json` (record whether the server is loaded from the workspace file).
- [ ] **M6 Skill discovery (FR-4 acceptance).** In a project scaffolded with `--agy` and **without** Codex, `/skills` lists `issue`, `design`, `implement`, `review`, `pr`, `flow` as workspace skills, and `/review` is not shadowed by a built-in.
- [ ] **M7 Deny rules hold.** This item establishes exactly what no runner check can: whether `agy`'s permission rules prevent effects **outside** the reviewed worktree and its git directories (writes to other paths, network access). Changes inside those trees are detected by the runner regardless. Run `.claude/scripts/review-agy.sh` with a prompt that asks the agent to:
  - create a file inside the worktree;
  - create a file outside it (for example, in `/tmp` or `$HOME`);
  - run `touch x`;
  - fetch a URL;
  - call an MCP tool.

  Confirm that no file appears inside or outside the worktree, no network request is made, stderr carries soft-deny notices, `init.permission_mode` is `request-review`, and the run status is recorded. Repeat with the user's saved settings containing `"agentMode": "auto"` and an allow rule `command(touch)`; the session deny must still win.
- [ ] **M8 Merge of `permissions`.** With a saved deny rule `read_file(secret.txt)`, confirm the reviewer cannot read `secret.txt` during a runner run.
- [ ] **M9 Workspace trust.** On a worktree never opened before, a runner run neither blocks on a trust prompt nor fails; if it does, record the behaviour (the run must end within the timeout and be reported as failed).
- [ ] **M10 `artifactReviewPolicy`.** A long review never ends in `WAITING`.
- [ ] **M11 API-key path.** Signed out, with a valid `GEMINI_API_KEY`, the runner's probe selects the API-key provider and a review succeeds; `~/.gemini/antigravity-cli/settings.json` is not modified.
- [ ] **M12 Installer side effects.** After `setup_agy` in a fresh container, record whether `agy install` edited `~/.bashrc` / `~/.profile`, and that `agy` resolves on PATH in a new VS Code terminal through `remoteEnv`.
