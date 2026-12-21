# Research: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

Scope: only the vendor behaviour this issue depends on. The `agy` facts #336 established (stream-json input, `init` / `result` events, session-only `--settings`, the probe) are in [../#336/research.md](../#336/research.md) and are not repeated.

Evidence levels follow #336:

- **verified-by-run**: observed by running the command in this container.
- **verified-by-help**: stated by the CLI's own `--help` output.
- **unobserved**: not shown by any run or help text. The design must not depend on it, or may depend on it only in a way that fails safe.

## Codex CLI (`codex-cli 0.179.0`)

| # | Fact | Level | Source |
| --- | --- | --- | --- |
| C1 | `echo … \| codex exec - --sandbox read-only --strict-config -c model="gpt-6.3-astra" -c model_reasoning_effort="high"` is accepted and answers | verified-by-run | Issue body; requirements dialogue |
| C2 | `--strict-config` rejects unknown configuration fields, but accepting the schema does not prove the backend serves the model | established | #308 / #333 practice, `.claude/skills/review/SKILL.md` Phase 3A |

C2 is why the runtime validation in [workflow.md](workflow.md) Step 10 runs a real prompt through the bumped config, not only `--strict-config`.

## Antigravity CLI (`agy`, signed in with an account)

| # | Fact | Level | Source |
| --- | --- | --- | --- |
| A1 | `agy models` prints one tab-separated `<id>\t<label>` line per model. For Gemini Neon the ids are `gemini-4-neon-high` ("Gemini Neon (High)"), `-xhigh`, `-medium`, `-low`. The other families (carbon, helium, hydrogen, orchestrator) and `claude-*` ids follow the same pattern | verified-by-run (design session, 2026-12-21; requirements dialogue) | `agy models` |
| A2 | **The catalog lists no base id `gemini-4-neon`.** Every Gemini id in the listing that has effort levels carries the level as its last `-` segment | verified-by-run (design session) | `agy models` |
| A3 | `agy --help` documents `--model` ("Model for the current CLI session") and `--effort` with the values `none\|low\|medium\|high\|xhigh\|max` | verified-by-help | requirements dialogue |
| A4 | A headless stream-json run, invoked the same way as the runner, with `--model gemini-4-neon-high` → exit 0, `init.model == "gemini-4-neon-high"`, `SUCCESS` | verified-by-run | requirements dialogue |
| A5 | The same with `--model gemini-4-neon-high --effort high` → exit 0, `init.model == "gemini-4-neon-high"`, `SUCCESS` | verified-by-run | requirements dialogue |
| A6 | The same with `--model gemini-4-neon --effort high` → exit 0, `init.model == "gemini-4-neon"`, `SUCCESS` | verified-by-run | requirements dialogue |
| A7 | `--model no-such-model-xyz` → exit 1, one `result` event with `status: "ERROR"` and `error: "invalid model selection (--model \"no-such-model-xyz\" --effort \"\"): model … is not recognized …"`, and **no** `init` event | verified-by-run | requirements dialogue |
| A8 | The `init` event carries no field that reports the reasoning effort | unobserved (none was seen; no field documented) | requirements dialogue |
| A9 | `~/.gemini/antigravity-cli/settings.json` holds no `model` key after the runs above, so `--model` was not persisted | verified-by-run (session-scoped flag per A3) | requirements dialogue |
| A10 | Whether `--model` with a Gemini id is accepted on the API-key path (`modelProvider: "gemini"`, `GEMINI_API_KEY`) | unobserved | — |
| A11 | Whether `--effort` changes behaviour when the model id already names an effort level | unobserved | — |

## Consequences for the design

1. **The form of the configured value (design §D2).** A1 and A2 show that the catalog's unit of selection is the effort-specific id. A4 shows that `init.model` then confirms exactly the catalog entry whose label names the effort ("Gemini Neon (High)"). With the base-id form (A6), `init.model` confirms only `gemini-4-neon`, which the catalog does not list, and A8 leaves the effort unconfirmable. The design therefore ships the catalog id together with a separate `effort` key (A5 shows the pair is accepted), and rejects a configuration where the two disagree.
2. **Rejection is visible (A7).** An unknown model fails before `init`, so the existing "exactly one `init` event" check already turns it into exit 4. The `error` field names the model, and the runner prints it. No vendor text has to be parsed.
3. **Confirmation (A4).** `init.model` equal to the requested id is the runtime confirmation that FR-3 asks for. It is checked only when a model was requested, because without `--model` the field holds `agy`'s own default, which the runner does not record (unchanged #336 behaviour).
4. **The API-key path (A10)** stays unverified. When `agy` rejects the configured id there, the run fails with exit 4 (fail-safe). It never falls back to another model. `docs/setup.md` tells API-key users how to unset the value.
5. **A11** is why the effort is recorded as what was *requested*. It counts as confirmed only through the model id: the consistency rule plus the `init.model` check. The design does not claim more.
