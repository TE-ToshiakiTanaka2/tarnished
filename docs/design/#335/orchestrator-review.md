# Orchestrator Review: #335 design artifacts

- **Reviewed against**: issue #335 Requirements (FR-1..FR-9, NFR-1..NFR-4, Out of Scope), with #336 as the validating second consumer
- **Author**: `designer` subagent (delegated)
- **Rounds used**: 1 return (round 0 review, round 1 send-back and re-review). Cap of 2 not reached
- **Outcome**: cleared for commit

## Claims verified against the code

| Claim in the design | Check | Result |
| --- | --- | --- |
| Relocating `templates/codex/.agents/skills` freezes installed files (changed mapping → preserve) | `templates/core/.devcontainer/scripts/refresh-assets.sh:486` | Confirmed |
| Relocating it deletes unchanged files in projects with explicit mappings (proven upstream removal) | same file, `:560-567` (`git ls-tree` empty → `removal_proven=true`) and `:521` | Confirmed |
| Pre-#335 updater hash `sha256:dfdee22…`, last changed in `0860b09` | `sha256sum`, `git log -1 -- <file>` | Confirmed |
| `refresh-legacy.json :: helper_hashes` entry shape (`commit`, `sha256`) | `jq` on the file | Confirmed |
| Old updater falls through to manifest/file evidence when `ai_profile` is not a Codex value | `codex_selected()` at `:347-365` | Confirmed |
| No bats suite sources `refresh-assets.sh` (so a `readonly` parity block cannot collide with `agents.sh`) | `grep` over `tests/` | Confirmed |

## Round 0 findings

### Blocking

- **B1 — dual lost on read-back.** Rows 3 (`--codex --reviewer none`) and 6 (`dual`) of the mapping table carry identical identifier keys, and `agent_selection_from_options` was specified as "ids when present, otherwise the legacy keys". A dual project would re-derive as row 3 on every maintenance path (`populate_setup_state_from_manifest`, `stage_render_placeholders`, `--create-manifest`, summary/banner), violating FR-3 and NFR-1.
- **B2 — dual's primary meaning lost in the neutral texts.** The neutral `AGENTS.md` tested `primary_agent_id` alone. In a dual project that key is `claude`, so a Codex session would take the reviewer-only branch, where today's rendered text ("Claude Code + Codex CLI") makes it primary.

### Accepted without change

- D1 (definition in `scripts/lib/agents.sh`, byte-identical marked block in `refresh-assets.sh`, parity test).
- D2 (three additive keys; `ai_profile` never extended).
- D3 (`--<id>` is an install flag; `--ai-profile` strict; `dual` excluded from `--primary`/`--reviewer`).
- D4 (shared sources stay under `templates/codex/`; ownership moves to capability-gated `common.sh` helpers).
- D5 (reviewer table; Codex row verbatim).
- D6 (test strategy, including the pre-#335 updater fixture).
- FR-3 read as selection equivalence. The issue's FR-3 acceptance text was amended by the orchestrator to say so, because FR-6/FR-7/FR-8 require rewording templates that every legacy invocation copies.

### Noted, user-visible

- The interactive prompt no longer offers `dual`; it stays reachable through `--ai-profile dual`. Follows from FR-5 and the accepted decision not to generalize `dual`.
- The closing banner prints the `.agents` skills line only when an agent that reads them is installed (today a Codex line is printed unconditionally).

## Round 1 re-review

- **B1 resolved.** `agent_selection_from_options` reads the identifier keys together with `ai_profile` of the same object; `ai_profile == "dual"` restores the dual selection; a consistency rule ties `ai_profile` to the ids; an inconsistent manifest is rejected and an inconsistent profile falls back to the legacy fields. Round-trip tests for every mapping row were added to the workflow (Steps 2, 4, 9). The contract sentence is identical in `design.md`, `api-spec.md`, and `flowchart.md`.
- **B2 resolved.** A canonical role rule (design §Data Flow 7) checks `dual` first, then identifier keys, then the legacy display table, then the unknown case. It is carried verbatim into `.tarnished/workflows/README.md`, `flow/references/execution.md`, and `AGENTS.md` between markers with a parity test, and by reference elsewhere. `/review` rung 2 was re-evaluated for a new-shape dual profile from a Claude session and from a Codex session; both match pre-#335 behavior.

## Carried into implementation

- The manifest consistency check must not tie `codex_enabled` to `installed_agents`: `codex_enabled` is inferred from `.codex/config.toml` presence and can legitimately disagree after a user deletes that file.
- Residual risk documented in D4: a pre-#335 updater in a future `agy`-only project would install `.codex/config.toml`. It cannot be fixed retroactively and adds rather than removes capability; it belongs in `docs/maintenance.md` (workflow Step 10) and in #336.
- Mermaid diagrams in `flowchart.md` and the shared snapshot were not rendered during design.
