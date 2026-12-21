# Orchestrator Review: #339 design artifacts

- **Reviewed against**: the Requirements section of issue #339 (FR-1 – FR-9, NFR-1 – NFR-4, acceptance criteria) and the two decisions the user made in the requirements dialogue (agy: repository configuration file as single source; Codex: bump the shared key).
- **Author**: `designer` subagent (delegated). **Reviewer**: orchestrator (main session).
- **Rounds used**: 0 returns. No blocking finding; nothing was sent back.

## Requirement coverage

Every FR/NFR is traced in `design.md` "Requirement trace" to a design section and a test. Checked individually:

| Requirement | Carried by | Verdict |
| --- | --- | --- |
| FR-1 | §D1, `reviewer_config.bats` 1–2, workflow Step 10.1–2 | carried |
| FR-2 | §D2 (`.tarnished/review-agy.json`, one declaration site; skills name the file, never an id) | carried |
| FR-3 | §D4 validation order, argv array, absent/unset → not passed, invalid/rejected → exit 4, `init.model` equality | carried |
| FR-4 | §D4 meta schema, §D5 label from the meta file | carried |
| FR-5 | §D4 "What does not change" | carried |
| FR-6 | §D4 "Resolution": path derived from the resolved `--worktree`; runner still run from the session root | carried |
| FR-7 | §D3: agent destination, plugin copy, mirror pair, gated refresh, downstream-edit story stated as for `.codex/config.toml` | carried |
| FR-8 | §D3 "Updater migration": hash of `2942806`, fixture, byte-identical copies | carried |
| FR-9 | §D6 table, including the `AGENTS.md` invariant rewrite and all mirrors | carried |
| NFR-1 – NFR-4 | §D1/§D2/§D5 guards, §D4 validation, §D3 compatibility, workflow Step 9 | carried |

## Decisions the issue did not settle — disposition

1. **Path `.tarnished/review-agy.json`** — accepted. The deciding argument is sound: FR-6 reads the issue worktree, a worktree holds only tracked files, and an `.agents/` path would need a `.gitignore` re-include that existing projects never receive. Confirmed against this repository's `.gitignore` (`.agents/*` is ignored with an allow-list; `.tarnished/` ignores only `refresh-state.json` and `backups/`).
2. **JSON read with `jq`** — accepted; no new dependency.
3. **Catalog id `gemini-4-neon-high` plus `effort: "high"`, with the consistency rule** — accepted. It is the form that lets `init.model` confirm the user's "Neon high" selection, and both values the issue asks for remain declared and recordable.
4. **The runner is the only reader/validator** — accepted (one parser).
5. **Unreadable → defaults with a warning; malformed → exit 4** — accepted; it is FR-3 read literally.
6. **Configuration read after the probe** — accepted; exit 3 keeps its meaning.
7. **Meta file gains `config` and `model_confirmed` even when the configuration is absent** — accepted. The acceptance criterion "with the configuration removed, the runner behaves exactly as before" is about the review run (agy argv, settings, exit codes, stdout, and the recorded model/effort values), all of which are unchanged; the meta file's only consumer, `/review`, reads `model` and `effort`. The additive fields make the absent case visible in evidence, which serves FR-4.
8. **New `tests/reviewer_config.bats`** — accepted.
9. **`docs/setup.md` verification table updated only for items actually run** — accepted.

## Findings

No Critical or blocking finding.

Worth noting (not blocking, carried into implementation review):

- **Existing `agy` projects** receive the configuration only after `--refresh` / root `--upgrade` and a commit; until then reviews run on agy's own defaults and are labelled so. This is a consequence of #336's code-derived destination rows, is documented in the design, and matches FR-3's absent clause.
- **API-key path** acceptance of the Gemini id is unverified (research A10); it fails safe (exit 4).
- The ID guards in `reviewer_config.bats` must be checked against the real tree during implementation (a pre-existing unrelated match would have to be handled explicitly, not by widening the exclusions silently).

## Shared snapshot

`docs/design/shared/{architecture,data-model,api-spec,class,sequence}.md` were updated in place (105 insertions, 37 deletions); no appended per-issue section was found.
