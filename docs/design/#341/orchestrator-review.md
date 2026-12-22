# Orchestrator Review: #341 design artifacts

- **Reviewed**: `docs/design/#341/{design,workflow}.md`, `docs/design/shared/{data-model,api-spec}.md` (regenerated)
- **Reviewed against**: issue #341 Requirements (FR-1 to FR-5, NFR-1 to NFR-4) and the two decisions accepted in the requirements dialogue (designer keeps `[1m]`; scope limited to the two delegated roles)
- **Author**: `designer` subagent (`.claude/agents/designer.md`, Claude dispatch, the pre-change pin)
- **Rounds used**: 0 returns (round 0 cleared)

## Requirement coverage

| Requirement | Carried by | Verdict |
| --- | --- | --- |
| FR-1 designer `claude-opus-5-6[1m]`, `effort: high` kept, mirror | design.md "Exact edits"; workflow Step 1 (`fm`, `cmp`, numstat `1 1`) | Carried |
| FR-2 executor `claude-sonnet-5-6` + `effort: high`, mirror | design.md "Exact edits"; workflow Step 2 (numstat `2 2`) | Carried |
| FR-3 delegation Model binding rows | design.md "Exact edits"; workflow Step 3 derives the expected rows from the frontmatter, so the table cannot drift from the channel | Carried |
| FR-4 shared snapshot | Both current-binding tables rewritten in this commit; one #341 Schemas / Migrations row added; workflow Step 4 states the exact expected grep result (one historical #333 row) | Carried |
| FR-5 nothing else changes | design.md "must not change" list; workflow Step 4 `git diff --quiet` and the scope listing | Carried, stricter than written (template mirrors included) |
| NFR-1 mirror byte-identity | workflow Steps 3 and 4 (`verify-mirrors.sh`) | Carried |
| NFR-2 one declaration site | workflow Step 4 `git grep -l` for the new IDs outside `docs/` | Carried |
| NFR-3 frontmatter diff limited to `model:` / `effort:` | workflow Step 2 `-U0` filter | Carried |
| NFR-4 existing suite green | workflow Step 4 regression run | Carried, see the note on `bats` below |

## Decisions the issue did not settle — verified

1. **No new test.** Verified: `git grep -E 'opus-5-5|sonnet-5-5' -- tests scripts` is empty, and no bats file reads agent frontmatter or the delegation table. A guard that spells a pin value would need rewriting at each re-pin, which is the cost #333 also declined. Accepted; mirror drift is already covered by `verify-mirrors.sh` and `asset-parity.yml`.
2. **The #333 history row keeps the old IDs.** FR-4 allows historical rows. Verified on the working tree: the FR-4 grep over `docs/design/shared` returns only `data-model.md:326`. The new #341 row names the old generation in words, so it adds no hit. Accepted.
3. **FR-5 check extended to the template mirrors.** Stricter than the requirement and consistent with the mirror invariants. Accepted.
4. **No per-issue `api-spec.md`, no diagram.** No key, schema, function or flow changes. Accepted.

## Noted, not blocking

- **`bats` is not on `PATH` in this container and no workflow under `.github/workflows/` runs the bats suite**, so "rely on CI" in workflow Step 4 would leave NFR-4 unverified. The executor is told to run the suite locally (`npx --yes bats tests/` is available through the pinned Node toolchain) and to report the result as run or not run.
- **Workflow Step 5 (runtime smoke check) cannot be performed by the executor**: it has no subagent dispatch tool. The orchestrator performs it after implementation and records the outcome in the PR body. Whether the running session re-reads agent definitions edited mid-session is itself unverified, so a result may only show the session-start pins; it is reported as observed, not as proof.
- The Error Handling rows about a runtime or account that does not serve a pinned model describe the documented override path, not a tested behaviour; the design says so.

## Verdict

Cleared for commit. No findings returned to the designer.
