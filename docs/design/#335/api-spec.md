# API Specification: #335 Generalize agent selection: independent primary/reviewer and vendor-neutral .agents assets

## Endpoints / Functions (delta)

### `setup.sh` CLI

| Option | Form | Description |
| --- | --- | --- |
| `--primary <agent>` | NEW | Primary agent id from the agent definition (`claude`, `codex`). Implies the agent is installed |
| `--reviewer <agent\|none>` | NEW | External reviewer id, or `none` for no configured reviewer. An id implies installation; it must differ from the primary |
| `--<agent>` | generalized | Install flag for every `optional` agent in the definition. Today only `--codex`; #336's `--agy` comes from its definition row. Never assigns a role by itself (roles follow the default-reviewer rule) |
| `--codex` | kept | Now the generated install flag for `codex`. Alone ≡ `--primary claude --reviewer codex` |
| `--ai-profile <claude-main\|codex-main\|dual>` | kept (legacy) | Fixes the selection as before; `--primary`/`--reviewer` must agree with it; `dual` excludes both |

Resolution rules, mapping table and defaults: [design.md](./design.md) §Data Flow 1–2; decision tree: [flowchart.md](./flowchart.md).

Mode compatibility of the new options:

| Mode | `--primary` / `--reviewer` / `--<agent>` |
| --- | --- |
| Initial single / monorepo init | Accepted |
| `--add-module` | Warning `--<opt> is ignored in add-module mode (AI agents were set up by the original --monorepo init)`; value reset |
| `--refresh`, bare rerun on an existing project | Rejected through `scaffold_flags_supplied` (existing guidance) |
| `--upgrade` | `print_error "--upgrade does not accept agent selection (--primary, --reviewer, --ai-profile, agent install flags); the manifest records it"` |
| `--create-manifest` | `print_error "--create-manifest does not accept agent selection (...)"` |

### Help and banner (output only)

- `show_help`: static entries for `--primary`, `--reviewer`, `--ai-profile` (legacy, with mapping), followed by a generated **Available Agents** block (`<id>  <display name>`; `--<id>  Install <display> (optional agent)` per optional agent).
- `common.sh::show_interactive_mode_error`: generated agent option lines.
- Setup summary: `AI Profile`, `Primary Agent`, `Review Agent`, `Installed agents: <display, …>` (replaces `Codex CLI: <bool>`).
- Closing banner: `AI workflow profile` / `Primary` / `Review` unchanged; `Claude workflow: /issue → …`; `.agents skills (<display names of installed reads_shared agents>): issue → design → implement → review → pr` only when at least one is installed.

### `scripts/lib/agents.sh` (NEW, sourced by `common.sh`)

Guarded against double sourcing (`_AGENTS_SH_LOADED`). Constants inside the parity block:

```bash
# >>> agent definition >>>
readonly -a AGENT_DEFINITIONS=(
    "claude|Claude Code|claude|always|false|"
    "codex|Codex CLI|codex|optional|true|.codex/config.toml"
)
readonly -a SHARED_AGENT_DESTINATIONS=(".agents/skills")
readonly -a AI_PROFILE_LEGACY_VALUES=("claude-main" "codex-main" "dual")
# <<< agent definition <<<
readonly SHARED_AGENT_ASSETS_SOURCE="codex"   # flavor dir holding AGENTS.md + .agents/skills
readonly AGENT_REVIEW_NONE="none"
```

| Function | Signature | Returns | Notes |
| --- | --- | --- | --- |
| `agent_ids` | `()` | ids, one per line, definition order | |
| `agent_optional_ids` | `()` | ids with `install == optional` | install flags, plugin load step 5, prompt "installed" seed |
| `agent_is_known` | `<id>` | 0 / 1 | `none` is never known |
| `agent_field` | `<id> <display\|command\|install\|reads_shared\|destinations>` | value on stdout; 1 if unknown id/field | |
| `agent_ids_json` | `()` | `["claude","codex"]` | for `jq --argjson` |
| `agent_ids_text` | `[<extra>...]` | `claude, codex[, extra]` | error/help text |
| `agent_selection_resolve` | `[--primary <id>] [--reviewer <id\|none>] [--ai-profile <p>] [--install <id>]...` | selection JSON on stdout, 0; `print_error` + 1 on invalid/contradictory input | pure; no globals read or written |
| `agent_selection_from_legacy` | `<ai_profile> <codex_enabled>` | selection JSON | frozen pre-#335 mapping (unknown `ai_profile` → `claude-main`, as `derive_agent_names` did) |
| `agent_selection_from_options` | `<json_object> [<codex_evidence_bool>]` | selection JSON, 0; 1 when identifier keys are present but invalid or inconsistent | Reads the identifier keys together with `ai_profile` from the same object. When the identifier keys are present, rendered, valid and consistent with `ai_profile`, they give `primary`, `review` and `installed`, and `ai_profile == "dual"` additionally restores the dual selection. When they are absent or unrendered, the legacy keys are used. When they are present but invalid or inconsistent, it returns 1. Input: profile object or `scaffold_options`. "Present" = all three keys (a subset is invalid); "consistent" = `ai_profile` absent, or equal to the ids' legacy projection, with `dual` admitted only for primary `claude`, reviewer `none`, `codex` ∈ installed (design §Data Flow 3) |

Selection JSON:

| Field | Type | Description |
| --- | --- | --- |
| `primary` | string | agent id |
| `review` | string | agent id or `none` |
| `installed` | array of string | definition order; includes every `always` agent |
| `ai_profile` | string | legacy projection (`claude-main` \| `codex-main` \| `dual`) |
| `codex_enabled` | boolean | `"codex" ∈ installed` |
| `primary_display` | string | display name, or `Claude Code + Codex CLI` (dual) |
| `review_display` | string | display name, `Manual review` (`none`), or `Cross-agent review` (dual) |
| `dual` | boolean | legacy dual selected |

### `setup.sh` (changed / new)

| Name | Signature | Description |
| --- | --- | --- |
| globals | `AI_PRIMARY_REQUESTED=""`, `AI_REVIEW_REQUESTED=""`, `AI_INSTALL_REQUESTED=()` | raw CLI inputs |
| globals | `AI_PRIMARY_ID="claude"`, `AI_REVIEW_ID="none"`, `AI_INSTALLED_AGENTS=("claude")` | resolved selection |
| globals (kept) | `AI_PROFILE`, `AI_PROFILE_SET`, `AI_PRIMARY_AGENT`, `AI_REVIEW_AGENT`, `CODEX_ENABLED` | legacy projections, written only by `apply_agent_selection` (except `AI_PROFILE`/`AI_PROFILE_SET` from parsing) |
| `apply_agent_selection` | `<selection_json>` | sets every resolved/projection global |
| `resolve_cli_agent_selection` | `()` | calls the resolver with the raw inputs; `exit 1` on error |
| `prompt_agent_selection` | `()` | replaces `prompt_ai_profile_selection` (rules in design D3) |
| `infer_scaffold_options` | unchanged signature | + `primary_agent_id`, `review_agent_id`, `installed_agents` at root scope (not when `single_lang` is set) |
| `populate_setup_state_from_manifest` | unchanged signature | source order: manifest ids → target profile ids → legacy keys; then `apply_agent_selection` |
| `stage_render_placeholders` | unchanged signature | uses the resolved selection; falls back to the target profile via `agent_selection_from_options`; passes ids to `replace_placeholders` |
| `stage_distribution` | unchanged | `declare -p` list gains `AI_PRIMARY_ID AI_REVIEW_ID AI_INSTALLED_AGENTS` |
| `load_selected_plugins` step 5 | — | for each `agent_optional_ids` in definition order: load `templates/<id>/plugin.sh` when installed (warn when missing); skipped in add-module mode |
| `scaffold_flags_supplied` | — | also true for `AI_PRIMARY_REQUESTED`, `AI_REVIEW_REQUESTED`, non-empty `AI_INSTALL_REQUESTED` |
| removed | `derive_agent_names`, `derive_agent_names_pair`, `configure_ai_profile`, `prompt_ai_profile_selection` | superseded by the selection JSON |

### `scripts/lib/common.sh` (changed / new)

| Name | Signature | Description |
| --- | --- | --- |
| `replace_placeholders` | `<target_dir> <project_name> [ai_profile] [primary_agent] [review_agent] [primary_agent_id=claude] [review_agent_id=none] [installed_agents="claude"]` | Adds `{{AI_PRIMARY_AGENT_ID}}`, `{{AI_REVIEW_AGENT_ID}}`, `{{AI_INSTALLED_AGENTS}}` (the last rendered as the fragment `a", "b` inside the template's `["…"]`). Ids validated with `agent_is_known` (`none` allowed for the reviewer); invalid → `print_error`, return 1, nothing rendered |
| `install_shared_agent_assets` | `<target_dir> <agent_id> <templates_root>` | Return 0 unless `agent_field <id> reads_shared` is `true`. Return 0 if `SHARED_AGENT_ASSETS_TARGET` equals `<target_dir>`. Copy `<templates_root>/${SHARED_AGENT_ASSETS_SOURCE}/AGENTS.md` → `AGENTS.md` (`copy_with_confirm`) and `…/.agents/skills` → `.agents/skills` (`mkdir -p` + `copy_dir_with_confirm`); set the guard. Missing source → `print_warning`, return 0 |
| `ensure_shared_agent_gitignore` | `<target_dir> <agent_id>` | Return 0 unless the agent reads shared assets. `touch`, trailing-newline normalization, then append only if `^# Codex Agent Skills (track shared workflow skills)$` is absent: the existing block (`.agents/*`, `!.agents/skills/`, `!.agents/skills/**`) — marker and contents byte-identical to today |
| `show_interactive_mode_error` | `()` | agent option lines generated from the definition |

### `scripts/lib/manifest.sh`

`manifest_options_valid <json>` — both shapes accepted; additional conjuncts (all keys optional):

```jq
((has("ai_profile") | not) or (.ai_profile | IN($legacy[])))
and ((has("primary_agent_id") | not) or (.primary_agent_id | IN($ids[])))
and ((has("review_agent_id") | not) or (.review_agent_id | IN($ids[] , "none")))
and ((has("installed_agents") | not) or
     (.installed_agents | type == "array" and all(.[]; IN($ids[])) and (unique | length) == length))
and (((has("primary_agent_id") and has("review_agent_id")) | not) or
     (.primary_agent_id != .review_agent_id))
and (. as $options | ((has("primary_agent_id") and has("installed_agents")) | not) or
     (.primary_agent_id | IN($options.installed_agents[])))
```

(The snippet shows the conjuncts' logic; the implementation binds `. as $options` once at the top as the existing filter does.) After the jq filter passes, and only when any identifier key is present, `manifest_options_valid` also requires `agent_selection_from_options "$json" >/dev/null` to succeed. That enforces "all three identifier keys or none" and the `ai_profile` consistency rule (`dual` ⇒ primary `claude`, reviewer `none`, `codex` ∈ installed; `codex-main` ⇒ primary `codex`; `claude-main` ⇒ primary ≠ `codex`), using the same single implementation as setup read-back. This means a dual manifest can never read back as row 3. With `--argjson ids "$(agent_ids_json)"` and `--argjson legacy` built from `AI_PROFILE_LEGACY_VALUES`. `codex_enabled` keeps its boolean check.

### `templates/codex/plugin.sh`

| Hook | Change |
| --- | --- |
| `plugin_copy` | copies `.codex/`; then `install_shared_agent_assets "$target_dir" codex "${PLUGIN_DIR}/.."` (replaces the direct `AGENTS.md` / `.agents` copies) |
| `plugin_post_copy` | unchanged settings merge, `setup_codex.sh` copy, `# Codex CLI Setup` block (`post_sh_add_block … "# Claude Code Plugin Setup"`), `# Codex CLI (track shared config only)` block; then `ensure_shared_agent_gitignore "$target_dir" codex` (replaces the inline block 5) |

### `refresh-assets.sh` (template + workspace, byte-identical)

| Function | Signature | Description |
| --- | --- | --- |
| parity block | — | byte-identical copy of the `agents.sh` marked block |
| `agent_enabled` | `<id>` | union of evidence (design §Data Flow 5); unknown ids in profile/manifest ignored |
| `legacy_codex_evidence` | `()` | frozen pre-#335 rules (profile `codex-main`/`dual`; manifest `codex_enabled`; `.agents/skills` with a pre-#335-shaped or absent profile) |
| `shared_assets_enabled` | `()` | any enabled `reads_shared` agent, or `.agents/skills` exists |
| `row_gated_off` | `<row_json>` | 0 when `dst` equals/is under a disabled agent's destination, or under a shared destination while `shared_assets_enabled` is false |
| removed | `codex_selected` | — |

CLI flags, exit codes and every other behavior are unchanged (FR-5: warn and exit 0; only unknown flags exit 1).

### `scripts/lib/refresh-legacy.json`

`helper_hashes += {"commit": "0860b09decdf69c80dcf4cc4487be7a1e160fc18", "sha256": "sha256:dfdee22faf57865df68efbaf5d82f82bd4b2bedba81ebc8f8a3e80d5aef750a1"}` — the pre-#335 shipped updater. `managed_path_catalogs` unchanged (the default catalog does not change).

### Reviewer table (`.claude/skills/review/SKILL.md` Phase 2)

| Id | Display | Flags | Kind | Availability | Invocation | Model / effort source | Artifact label | When unavailable |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `codex` | Codex CLI | `--codex` (exec); `--builtin` (built-in review; opt-in only, never automatic) | external CLI | `command -v codex` | exec: ``echo "${REVIEW_PROMPT}" \| codex exec - -C "$ISSUE_WORKTREE" --sandbox read-only -c model="${REVIEW_MODEL}" -c model_reasoning_effort="${REVIEW_EFFORT}"`` (omit a `-c` whose value is `default`; `--strict-config`; minimal runtime check). builtin: `codex review --base "$BASE_COMMIT"` from `ISSUE_WORKTREE` with the same `-c` overrides, after confirming `HEAD == REVIEWED_HEAD`; receives neither ground truth — record that limitation | `ISSUE_WORKTREE/.codex/config.toml :: model`, `:: model_reasoning_effort`; `default` when unset/unreadable | `Codex CLI (model: <resolved model>, reasoning effort: <resolved effort>)` | stop with `npm install -g @openai/codex`; unauthenticated → `codex login`, or the Claude-native reviewer with user consent |
| `claude` | Claude Code | `--claude` | native | only when the current session is Claude Code (never from another agent's session) | `code-reviewer` subagent with the Review Prompt Template (general-purpose read-only subagent when `.claude/agents/code-reviewer.md` is absent) | session model and effort (`code-reviewer` has no pin) | `Claude Code code-reviewer (model: <session model>, reasoning effort: <session effort>)`, suffixed `— fallback review` when reached by rung 4 | — |

Ladder (design §Data Flow 6), in four rungs:

1. The explicit flag.
2. The configured reviewer, matched by identifier. It is used when it has a row, differs from the primary agent and is available. The primary is resolved by the role rule below, so in `dual` it is the active session's agent.
3. The first available external row in table order whose id is not the active session's agent.
4. The fallback. In a Claude Code session this is the native `code-reviewer` subagent. In other sessions it is a fresh-context read-only subagent, otherwise labelled self-review.

With a new-shape dual profile, a Claude session reaches Codex at rung 3 (else `code-reviewer`). A Codex session reaches the fallback. Both are today's outcomes; see the table in design §Data Flow 6.

### Role rule (shared texts, design §Data Flow 7)

Canonical text, carried verbatim by `.tarnished/workflows/README.md` ("Which role you hold"), `.agents/skills/flow/references/execution.md` and `templates/codex/AGENTS.md`:

> **Which role you hold.** Your agent id is the name of your CLI command (`claude`, `codex`, …). Read `.tarnished/agent-profile.json`, then apply the first rule that matches:
>
> 1. `ai_profile` is `dual`: you are the primary agent, whichever installed agent you are. The session the user is driving runs the lifecycle, and its review comes from a different agent or a fresh context. Check this before the identifier keys.
> 2. `primary_agent_id` is present and rendered: you are the primary agent if it equals your id. You are the configured review agent if `review_agent_id` equals your id.
> 3. Otherwise, for a profile written before identifier keys existed, map `primary_agent` and `review_agent` through the legacy table, then apply rule 2 to the result. The legacy table maps `Claude Code` to `claude` and `Codex CLI` to `codex`. `Claude Code + Codex CLI` means rule 1. `Manual review` and `Cross-agent review` mean no configured review agent.
> 4. Otherwise (the profile is absent or unreadable, or its values are still unrendered `{{…}}` placeholders), the binding is unknown. Act as the primary agent for what the user asks.
>
> The primary agent drives the full lifecycle. Every other agent, whether the configured review agent or an installed agent without a role, focuses on independent review. It does not take over implementation unless the primary agent or the user explicitly asks it to apply fixes. In every case the user's requested scope comes first.

Referenced, not restated, by:

- `.agents/skills/review/SKILL.md` step 4;
- `.tarnished/workflows/review.md` rungs 1–2;
- `_shared/delegation/SKILL.md`, where `"primary"`/`"review"` resolve as dual first, then the identifier keys, then the legacy display table;
- `templates/claude/CLAUDE.md` ("When Claude Code holds the primary role under the role rule …").

Legacy display table (profiles without identifier keys):

| Field value | Resolves to |
| --- | --- |
| `review_agent: "Codex CLI"` | `codex` |
| `review_agent: "Claude Code"` | `claude` |
| `review_agent: "Manual review"` / `"Cross-agent review"` / unrendered / other | no configured reviewer |
| `primary_agent: "Claude Code"` / `"Codex CLI"` | `claude` / `codex` |
| `primary_agent: "Claude Code + Codex CLI"` (dual) | the active session's agent |

`argument-hint` stays `"[target_branch] [--codex|--claude|--builtin]"` (mirrors the flags column).

## Input/Output Schemas

### Input — `.tarnished/agent-profile.json` (template; the three additive keys follow `review_agent`)

```json
{
  "ai_profile": "{{AI_PROFILE}}",
  "primary_agent": "{{AI_PRIMARY_AGENT}}",
  "review_agent": "{{AI_REVIEW_AGENT}}",
  "primary_agent_id": "{{AI_PRIMARY_AGENT_ID}}",
  "review_agent_id": "{{AI_REVIEW_AGENT_ID}}",
  "installed_agents": ["{{AI_INSTALLED_AGENTS}}"],
  "workflow_source": ".tarnished/workflows",
  "roles": {
    "orchestrator": { "agent": "primary", "model": null },
    "designer": { "agent": "primary", "model": null },
    "executor": { "agent": "primary", "model": null },
    "external-reviewer": { "agent": "review" }
  }
}
```

| Field | Type | Required | Description |
| --- | --- | --- | --- |
| `ai_profile` | string | Yes (legacy) | Always one of `claude-main`, `codex-main`, `dual` (projection) |
| `primary_agent` | string | Yes (legacy) | Display string |
| `review_agent` | string | Yes (legacy) | Display string |
| `primary_agent_id` | string | No (absent pre-#335) | Agent id; authoritative when present and rendered |
| `review_agent_id` | string | No | Agent id or `none` |
| `installed_agents` | array of string | No | Agent ids, definition order, includes `claude` |
| `workflow_source` | string | Yes | unchanged |
| `roles` | object | No | unchanged; `"primary"`/`"review"` resolve through the id keys first, display strings otherwise |

### Input — `.tarnished-manifest.json :: scaffold_options`

Existing keys unchanged (`languages`, `services`, `github_actions_enabled`, `auto_tag_enabled`, `ai_profile`, `codex_enabled`, `zed_enabled`, `monorepo`); additive, root scope only: `primary_agent_id`, `review_agent_id`, `installed_agents` (same types). Example for `--primary codex --reviewer none`:

```json
{"languages":["rust"],"services":[],"github_actions_enabled":false,"auto_tag_enabled":false,
 "ai_profile":"codex-main","codex_enabled":true,"zed_enabled":false,"monorepo":false,
 "primary_agent_id":"codex","review_agent_id":"none","installed_agents":["claude","codex"]}
```

### Output — rendered profile for `--codex`

```json
  "ai_profile": "claude-main",
  "primary_agent": "Claude Code",
  "review_agent": "Codex CLI",
  "primary_agent_id": "claude",
  "review_agent_id": "codex",
  "installed_agents": ["claude", "codex"],
```

## Error Handling

| Error | Code/Type | Description |
| --- | --- | --- |
| `--primary requires a value (one of: claude, codex)` | exit 1 | missing value |
| `--reviewer requires a value (one of: claude, codex, none)` | exit 1 | missing value |
| `Unknown agent '<x>' for --primary (valid: claude, codex)` | exit 1 | includes `none` for `--primary` |
| `Unknown agent '<x>' for --reviewer (valid: claude, codex, none)` | exit 1 | |
| `--primary and --reviewer name the same agent '<id>'; choose a different reviewer or --reviewer none` | exit 1 | FR-2 |
| `--ai-profile <p> implies primary '<a>' and reviewer '<b>'; remove --primary/--reviewer or make them agree` | exit 1 | FR-3 contradiction |
| `dual is a legacy profile and cannot be combined with --primary/--reviewer` | exit 1 | accepted decision 4 |
| `Unknown --ai-profile '<p>' (expected: claude-main, codex-main, dual)` | exit 1 | unchanged text, list from `AI_PROFILE_LEGACY_VALUES` |
| Agent options in `--upgrade` / `--create-manifest` | exit 1 | see mode table |
| Agent options against an existing project | exit 1 | existing "scaffold flags" guidance |
| Agent options in `--add-module` | warning, reset | |
| `Invalid manifest scaffold options` | exit 1 | invalid identifier keys (unknown id, wrong type, duplicates, primary = reviewer, primary ∉ installed, only some of the three keys present, inconsistent with `ai_profile` — e.g. `dual` with ids other than claude/none/codex-installed) |
| `agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields` | warning | setup reading a hand-edited profile; falls back to `agent_selection_from_legacy`, so `ai_profile` (including `dual`) wins |
| `replace_placeholders: invalid agent id '<x>'; refusing to render` | return 1 | fail closed |
| `<Display> plugin not found, skipping` | warning | installed optional agent without `templates/<id>/plugin.sh` |
| `shared agent assets not found under <root>; skipping AGENTS.md/.agents/skills` | warning, return 0 | `install_shared_agent_assets` |
| `invalid agent profile; preserving installed capabilities; repair profile when convenient` | refresh warning, exit 0 | unchanged text; now also for wrong-typed identifier keys |
