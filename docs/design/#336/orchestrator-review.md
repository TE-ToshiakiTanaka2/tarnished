# Orchestrator Review: #336 design artifacts

- **Reviewed against**: issue #336 Requirements (FR-1..FR-10, NFR-1..NFR-4, Out of Scope) and the seven decisions settled with the user during requirement gathering
- **Author**: `designer` subagent (delegated)
- **Rounds used**: 1 return (round 0 review, round 1 send-back and re-review). Cap of 2 not reached
- **Outcome**: cleared for commit

## Evidence gathered before the design

The issue body said its `agy` details "must be confirmed against the real CLI". Before dispatching the designer, the orchestrator installed `agy` 1.5.27 into a scratch HOME (the real home and PATH were not touched), read the official installer script in full, captured `--help` for the CLI and its subcommands, downloaded the official docs as raw markdown, and ran unauthenticated headless probes. No Google credentials exist in this container, so no signed-in behaviour was observed by anyone in this run. `research.md` grades each relied-on fact as verified-by-run, verified-by-help, or documented-only.

## Claims verified by the orchestrator

| Claim in the design | Check | Result |
| --- | --- | --- |
| `-p` takes the prompt as an argv value; piping into `-p` fails | `echo … \| agy -p --output-format json` → exit 2 | Confirmed |
| An unauthenticated headless run blocks about 61 s, then exits 1 with `status: "ERROR"`; `--print-timeout` does not shorten it | two timed runs | Confirmed |
| `agy models` fails immediately when signed out | run | Confirmed (exit code not recorded) |
| The API-key provider can be selected per run with `--settings '{"modelProvider":"gemini"}'` | run with a dummy key reached the Gemini API in ~1 s (HTTP 400) | Confirmed |
| Installer: default `~/.local/bin/agy`, exits 0 when the binary exists, sha512-verified, no `sudo`, ends with `agy install` | read `install.sh` (242 lines) and ran it in the scratch HOME | Confirmed |
| Settings keys `agentMode`, `toolPermission: request-review`, `allowNonWorkspaceAccess`, `artifactReviewPolicy`, `disableSlashCommands`, `model`; permission actions `write_file`, `command`, `mcp`, `read_url`, `execute_url`; Deny > Ask > Allow | `grep` over raw `settings.md`, `permissions.md`, `cli_reference.md` | Present as cited (documented-only) |
| stream-json input is one `{"event":"user","message":{"content":…}}` line | `cli_headless.md` "Send a prompt" | Present as cited (documented-only) |
| Workspace `.agents/mcp_config.json` is a documented location, but the doc bundled in the binary omits it | `mcp.md:104-105` vs `agy-customizations/docs/mcp_servers.md` | Confirmed conflict |
| The merged updater enables an agent when one of its own destinations exists | `refresh-assets.sh :: agent_enabled` | Confirmed — this is the basis of B1 |
| `remoteUser` is fixed to `vscode`, so `/home/vscode/.local/bin` is a safe literal | `templates/core/.devcontainer/devcontainer.json:30` | Confirmed |

## Round 0 findings

### Blocking

**B1 — A user's own `.agents/mcp_config.json` would be replaced in projects that never selected `agy`.** The generic #335 rule enables an agent when any of its own destinations exists on disk. With `.agents/mcp_config.json` as `agy`'s destination and a derived mandatory refresh row, a Claude-only or Codex-only project whose developer wrote a workspace MCP config for Antigravity would have it backed up and replaced at every container start. The first draft relied on this evidence for the workspace (§D8).

### Notes

- **N1** — the draft described `agy`-specific fall-through behaviour for `/review` that read as a new rule beside the one the `codex` row uses.
- **N2** — the manual checklist required items to be "fixed or documented before merge", but no signed-in user is available in this run; the limitation has to live in the documentation, not only in the PR.

## Round 1 — what the designer revised

- **B1 resolved.** Own-destination evidence in `agent_enabled` is confined to the frozen Codex branch; `agy` (and any later agent) is enabled only by identifier keys in the profile or the manifest. The design states the behaviour for the workspace (not reconciled; kept current by `verify-mirrors.sh`), for an `agy` project with malformed identifier fields or a missing manifest (row skipped, live file and state entry kept, nothing deleted), and that Codex's result is identical for every input, including the 071986d case. Tests were added for a user-authored file in four project shapes under container-start refresh, `--refresh` and root `--upgrade`.
- **N1 resolved.** The `agy` row goes through the same unavailable and failed-run rules as the `codex` row; its only row-specific items are the probe (which includes sign-in) and "runner exit 4 or 5 is a failed run, never a saved review".
- **N2 resolved.** `docs/setup.md` gets a "Verification status" note listing unrun checklist items and stating that the reviewer path is not yet verified end to end against a signed-in CLI.

Re-review: the revised §5, §D7 "Agent evidence", §D8 and the shared `api-spec.md` are consistent, and the old wording no longer appears.

## Departures from the issue's wording, accepted

1. **FR-8.** The `agy` refresh row is derived in updater code from the agent definition instead of being added to the default `refresh.json`. Already-installed updaters read the upstream catalog and cannot gate `agy`, so a catalog row would reach every existing project. The issue's FR-8 text was amended to match (2026-12-10).
2. **FR-6 vs FR-3.** Tarnished code writes nothing under `~/.gemini`, but the official installer that FR-3 mandates ends with `agy install`, which creates CLI state there. The side effect is documented rather than suppressed.
3. **`--ai-profile dual --agy` is rejected**, following the settled decision not to extend `dual`.

## Known limits carried into implementation

- Every signed-in behaviour is documented-only: a successful headless response, deny-rule enforcement, workspace trust prompts, workspace MCP loading, skill discovery. The design's fail-safe rule means a wrong assumption makes a review fail rather than pass, but the reviewer path may turn out not to work at all until checklist items M1–M12 are run by someone who can sign in.
- `agy` is closed-source and self-updating; flags verified against 1.5.27 can change without notice.

## Amendment after independent review (2026-12-10)

The independent review of the implementation (`docs/review/#336/review.md`) showed that the statement above — "a wrong assumption makes a review fail rather than pass" — holds for the review *result* but overclaimed for *effects*: the original fingerprint missed content changes under already-ignored paths and git-internal files, and nothing observes effects outside the worktree. The runner now adds a ctime scan of the worktree and its git directories, and the design documents were amended in place to state the remaining limit: writes to other paths and network access during an `agy` review are prevented only by `agy`'s own permission rules, which stay unverified until checklist item M7 is run. The orchestrator's round-0 design review did not catch this.
