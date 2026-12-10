# Design: #335 Generalize agent selection: independent primary/reviewer and vendor-neutral .agents assets

## Context

This section summarizes the slice of `../shared/architecture.md` and `../shared/data-model.md` that this issue acts on, as it stood on `develop` at `c0dd635`. It is duplicated on purpose so that this file can be read on its own.

**Shell layering.** `setup.sh` (flag parsing, mode selection, plugin loading, staging for `--upgrade` / `--create-manifest`) → `scripts/lib/common.sh` (copy/merge/gitignore/placeholder helpers, `MANIFEST_EXCLUDE_GLOBS`) and `scripts/lib/manifest.sh` (manifest read/write/validate) → `templates/<flavor>/plugin.sh`. The dependency is one-way. Plugins never call `setup.sh` machinery.

**Agent selection today.** Two globals carry it: the boolean `CODEX_ENABLED` (from `--codex`) and the enum `AI_PROFILE` ∈ {`claude-main`, `codex-main`, `dual`} (from `--ai-profile`, or from the four-item interactive menu). `configure_ai_profile` forces `CODEX_ENABLED=true` for `codex-main` and `dual`. `derive_agent_names` turns the pair into display strings: `Claude Code` / `Codex CLI` / `Manual review` / `Claude Code + Codex CLI` / `Cross-agent review`. The allowed-value list is repeated in `validate_argument_combinations`, `stage_render_placeholders`, `manifest.sh::manifest_options_valid` and `refresh-assets.sh::codex_selected`. Claude Code is always installed (`templates/claude` is loaded at step 4 of `load_selected_plugins`). Codex is loaded at step 5 only when `CODEX_ENABLED`.

**Persistence.** `.tarnished/agent-profile.json` is rendered from `templates/agent-workflows/.tarnished/agent-profile.json` by `replace_placeholders` (`{{AI_PROFILE}}`, `{{AI_PRIMARY_AGENT}}`, `{{AI_REVIEW_AGENT}}`). It also carries the placeholder-free `roles` map (`agent`: `primary` / `review` / a concrete identifier). It is project-owned: refresh never rewrites it, and it is excluded from manifests. The workspace copy `/workspace/.tarnished/agent-profile.json` is the *unrendered* template, and `scripts/verify-mirrors.sh` keeps the two byte-identical. Every root scaffold writes `.tarnished-manifest.json` through `infer_scaffold_options`, whose `scaffold_options` has `ai_profile` (read back from the rendered profile) and `codex_enabled` (from whether `.codex/config.toml` exists). `--upgrade` and `--create-manifest` repopulate the globals from `scaffold_options` (`populate_setup_state_from_manifest`) and re-render staging placeholders (`stage_render_placeholders`).

**Shared `.agents` assets.** `templates/codex/plugin.sh` copies `AGENTS.md` (placeholder-bearing and copy-once: excluded from manifests, and preserved by refresh), `.codex/` and `.agents/skills/` (six thin lifecycle skills plus `agents/openai.yaml` and `flow/references/execution.md`). It also appends two gitignore blocks, in this order: `# Codex CLI (track shared config only)` and `# Codex Agent Skills (track shared workflow skills)`. `refresh.json :: managed_paths` maps `templates/codex/.agents/skills → .agents/skills` (overlay `.agents/skills.local`) and `templates/codex/.codex/config.toml → .codex/config.toml`. `refresh-assets.sh::main` skips those two rows unless `codex_selected()` holds. That check is: the profile's `ai_profile` is `codex-main` or `dual`, else the manifest has `codex_enabled == true`, else `.codex/config.toml` exists, else `.agents/skills` exists. A profile whose `ai_profile` is outside the three values gets the warning "invalid agent profile; preserving installed capabilities" and falls through to the remaining checks.

**Refresh ownership rules relevant to relocation.** `.tarnished/refresh-state.json` binds each installed file to its complete mapping `{repo, src, dst, overlay}`. If a prior entry's mapping differs from the current mapping, the file is *preserved* and never updated again ("changed mapping … preserve previous ownership"). If a mapped `src` is absent from the upstream commit (`git ls-tree` empty), that counts as *proven upstream removal*: every unchanged upstream-origin file under that mapping is deleted. Destination mappings must not overlap (`valid_catalog`). `scripts/lib/refresh-legacy.json` holds historic default catalogs (for one-time adoption of `use_default_managed_paths`) and the hashes of shipped legacy `refresh-assets.sh` versions (for trusted updater migration by `setup.sh --refresh`).

**Review resolution today.** `.claude/skills/review/SKILL.md` Phase 2 is a prose ladder: an explicit `--codex|--builtin|--claude` flag, then the configured review agent (matched loosely against the display string), then `command -v codex`, then the Claude-native `code-reviewer` fallback. Phase 3A/3B hard-code the `codex exec` / `codex review` invocations, and the artifact label is `Codex CLI (model: …, reasoning effort: …)`. The two other levels repeat the ladder: `.tarnished/workflows/review.md` (the contract) and `.agents/skills/review/SKILL.md` (the projection).

## Architecture Overview (delta)

**One agent definition.** A new leaf library `scripts/lib/agents.sh`, sourced by `common.sh`, holds one record per known agent: identifier (equal to the CLI command name), display name, command, installation class, whether the agent reads the shared `.agents/` + `AGENTS.md` assets, and the refresh destinations the agent owns. Every installer-side consumer derives what it needs from this table: CLI validation, error lists, the `--<id>` install flags, prompt menus, plugin loading, display strings, manifest validation, placeholder rendering and help text. The standalone `refresh-assets.sh` cannot source it. It therefore carries a byte-identical copy of the table between `# >>> agent definition >>>` markers, and a new test diffs the two blocks.

**Independent selection.** One pure resolver, `agent_selection_resolve`, turns any combination of `--primary`, `--reviewer`, `--ai-profile` and agent install flags into a selection: primary id, reviewer id or `none`, installed set, plus the legacy projections (`ai_profile`, `codex_enabled`, display strings). It enforces the validation and contradiction rules. The CLI path, the interactive prompts, maintenance staging (from the manifest or profile) and `--create-manifest` inference all go through it. Legacy inputs are mapped at this boundary. The legacy keys are always written, and `ai_profile` is always one of the three historical values, so older installed consumers keep working.

**Machine-readable profile.** Three keys are added to `.tarnished/agent-profile.json` and `scaffold_options`: `primary_agent_id`, `review_agent_id` (an id or `"none"`) and `installed_agents`. When they are present, consumers resolve by identifier. When they are absent (pre-#335 projects), consumers apply the frozen legacy rules, which reproduce today's behavior exactly.

**Vendor-neutral `.agents` without relocation.** The source path `templates/codex/.agents/skills` (and `templates/codex/AGENTS.md`) is kept: under the refresh ownership rules, relocating it would freeze or delete installed skills (see Implementation Notes §D4). Ownership moves from "the Codex plugin" to two capability-gated `common.sh` helpers, `install_shared_agent_assets` and `ensure_shared_agent_gitignore`. Every agent plugin calls them unconditionally with its own id, and the definition's `reads_shared` column decides whether anything happens. The wording becomes neutral. `flow/references/execution.md` is split into a shared file plus per-vendor files named `execution-<agent id>.md`. `openai.yaml` and `.codex/config.toml` stay Codex-specific. `refresh-assets.sh::codex_selected` is replaced by capability gating: an agent-owned destination is refreshed when that agent is enabled, and the shared destination is refreshed when any enabled agent reads it. The legacy evidence chain is kept for old projects.

**Reviewer table.** `/review` Phase 2 becomes a lookup in a reviewer table authored in `.claude/skills/review/SKILL.md`. Each row has these columns: id, flags, kind, availability check, invocation, model/effort source, artifact label and the hint shown when the reviewer is unavailable. The configured reviewer is matched by identifier, with a fixed legacy display-string table for old profiles. The Codex row reproduces today's `codex exec` / `codex review` commands and artifact label verbatim. The contract and the `.agents` projection reference the table instead of naming Codex.

**Validation against #336.** Adding `agy` then takes one `AGENT_DEFINITIONS` row (plus its test-enforced copy in `refresh-assets.sh`), one reviewer-table row, an `execution-agy.md` beside `execution-codex.md`, and `templates/agy/`. `--agy`, `--primary agy`, `--reviewer agy`, prompt entries, manifest validation, plugin loading, help text, refresh gating of its destinations and installation of the shared assets for an `agy`-only project all follow from the definition, without editing any other enumeration.

## Module Structure (delta)

```
scripts/lib/
├── agents.sh            # NEW. Agent definition block + accessors + selection resolver/mappers
├── common.sh            # sources agents.sh; replace_placeholders gains 3 id placeholders;
│                        #   NEW install_shared_agent_assets / ensure_shared_agent_gitignore;
│                        #   show_interactive_mode_error lists agent options from the definition
├── manifest.sh          # manifest_options_valid: definition-driven ids + legacy values, both shapes
└── refresh-legacy.json  # helper_hashes += shipped pre-#335 refresh-assets.sh (0860b09, sha256 dfdee22…)
setup.sh                 # globals, --primary/--reviewer/--<agent>, validation, resolver use,
                         #   generalized load order step 5, prompts, summary, banner, help,
                         #   infer_scaffold_options, populate_setup_state_from_manifest,
                         #   stage_render_placeholders, stage_distribution state list
templates/
├── agent-workflows/.tarnished/
│   ├── agent-profile.json          # + primary_agent_id, review_agent_id, installed_agents
│   └── workflows/{review,README}.md # reviewer resolution by table/identifier; ".agents projection"
├── claude/.claude/skills/
│   ├── review/SKILL.md             # Phase 2 = reviewer table + identifier ladder (canonical)
│   └── _shared/delegation/SKILL.md # external-reviewer channel → "reviewer table"; id resolution
├── claude/CLAUDE.md                # neutral wording for AGENTS.md / .tarnished (FR-8)
├── codex/
│   ├── plugin.sh                   # delegates AGENTS.md + .agents/skills + .agents gitignore
│   │                               #   block to the shared helpers; keeps .codex/, setup_codex.sh,
│   │                               #   post.sh block, .codex gitignore block
│   ├── AGENTS.md                   # neutral shared entrypoint (path kept: shared-asset source)
│   └── .agents/skills/             # path kept: shared-asset source (refresh-compat)
│       ├── */SKILL.md              # neutral wording; frontmatter `name:` unchanged
│       ├── */agents/openai.yaml    # unchanged (Codex-only UI metadata, inert to other readers)
│       └── flow/references/
│           ├── execution.md        # shared part only (scope, erd lookup, roles, delegation, verify)
│           └── execution-codex.md  # NEW. Codex tool translation, session defaults,
│                                   #   $skill invocation, bypass flag note (moved from AGENTS.md)
└── core/.devcontainer/scripts/refresh-assets.sh
                                    # codex_selected → agent table + capability gating
.devcontainer/scripts/refresh-assets.sh   # workspace copy, byte-identical
.tarnished/agent-profile.json             # workspace mirror, byte-identical (unrendered)
.agents/                                  # workspace mirror of templates/codex/.agents
.claude/skills/{review,_shared/delegation}/SKILL.md, .tarnished/workflows/{review,README}.md
                                          # workspace mirrors
AGENTS.md (workspace), docs/setup.md, docs/maintenance.md, docs/design/shared/*   # FR-8
tests/
├── agent_definition.bats    # NEW. FR-1 parity + shape checks
├── agent_selection.bats     # NEW. resolver matrix, CLI validation, prompt, legacy≡new trees
├── fixtures/refresh-assets.pre-335.sh   # NEW. verbatim c0dd635 updater (old-updater tests)
└── (updated) manifest, refresh_assets, setup_maintenance, setup_upgrade, plugin_tracking,
    plugin_idempotency, setup_mise_scaffold, setup_create_manifest
```

No new `verify-mirrors.sh` pair is needed: every touched mirrored file belongs to an existing pair (`.agents` ≡ `templates/codex/.agents`, `.claude/skills` ≡ template, `.tarnished/workflows/*.md`, `.tarnished/agent-profile.json`, `.devcontainer/scripts/refresh-assets.sh`). `scripts/lib/agents.sh` has no workspace mirror. Its parity with `refresh-assets.sh` is a content check *inside* a file, which `verify-mirrors.sh` (whole-file `diff -r`) cannot express, so `tests/agent_definition.bats` carries it.

## Interface Design (delta)

Signatures, schemas and error texts are in [api-spec.md](./api-spec.md). The decision flow is in [flowchart.md](./flowchart.md).

### Public API / Functions

| Name | Signature | Description |
| --- | --- | --- |
| `agent_ids` | `() -> ids on stdout` | All ids in definition order |
| `agent_optional_ids` | `() -> ids` | Ids with installation `optional` (these get a `--<id>` flag and a `templates/<id>/plugin.sh` load) |
| `agent_is_known` | `(id) -> 0/1` | Membership test |
| `agent_field` | `(id, field) -> value` | `display`, `command`, `install`, `reads_shared`, `destinations` |
| `agent_ids_json` | `() -> JSON array` | For `jq --argjson` validation |
| `agent_ids_text` | `([extra...]) -> "claude, codex[, none]"` | Error and help lists |
| `agent_selection_resolve` | `([--primary id] [--reviewer id\|none] [--ai-profile p] [--install id]...) -> selection JSON / exit 1` | The only place where selection rules live |
| `agent_selection_from_legacy` | `(ai_profile, codex_enabled) -> selection JSON` | Frozen pre-#335 mapping |
| `agent_selection_from_options` | `(json_object, [codex_evidence]) -> selection JSON / exit 1` | Reads the identifier keys together with `ai_profile` from the same object. When the identifier keys are present, rendered, valid and consistent with `ai_profile`, they give `primary`, `review` and `installed`, and `ai_profile == "dual"` additionally restores the dual selection. When they are absent or unrendered, the legacy keys are used. When they are present but invalid or inconsistent, it returns 1. Accepts a profile object or `scaffold_options` |
| `apply_agent_selection` (setup.sh) | `(selection_json)` | Sets every global (ids, installed array, `AI_PROFILE`, `CODEX_ENABLED`, display names) |
| `prompt_agent_selection` (setup.sh) | `()` | Replaces `prompt_ai_profile_selection` |
| `install_shared_agent_assets` (common.sh) | `(target_dir, agent_id, templates_root)` | Installs `AGENTS.md` + `.agents/skills` once per run when the agent reads shared assets |
| `ensure_shared_agent_gitignore` (common.sh) | `(target_dir, agent_id)` | Marker-guarded `.agents` block (marker unchanged) |
| `replace_placeholders` (common.sh) | `+ [primary_agent_id] [review_agent_id] [installed_agents]` | Renders the three new profile placeholders |
| `resolve_cli_agent_selection` (setup.sh) | `()` | Calls `agent_selection_resolve` with the raw CLI inputs; `exit 1` on error (used in validation and for the final resolution) |
| `agent_enabled` / `legacy_codex_evidence` / `shared_assets_enabled` / `row_gated_off` (refresh-assets.sh) | `(id)` / `()` / `()` / `(row_json)` | Replace `codex_selected`; `legacy_codex_evidence` holds the frozen pre-#335 Codex rules |

`derive_agent_names`, `derive_agent_names_pair` and `configure_ai_profile` are removed. Their single remaining responsibility (display strings) is a field of the selection JSON. The shared api-spec entry for `derive_agent_names` is replaced accordingly.

### Type Definitions (delta)

**Agent definition record** (`AGENT_DEFINITIONS`, pipe-separated, one line per agent):

| Field | Values | Meaning |
| --- | --- | --- |
| `id` | `^[a-z][a-z0-9-]*$`, ≠ `none` | Identifier = CLI command name (accepted decision 1) |
| `display` | free text without `\|` | Human name used in `primary_agent` / `review_agent` and menus |
| `command` | executable name | CLI command (equal to `id` for every current agent; kept as FR-1 names it) |
| `install` | `always` \| `optional` | `always`: installed in every root scaffold by its fixed plugin slot (Claude). `optional`: installed only when selected; template `templates/<id>/` |
| `reads_shared` | `true` \| `false` | Reads the shared `AGENTS.md` + `.agents/skills` |
| `destinations` | comma-separated refresh `dst` values, may be empty | Refresh destinations this agent owns; gated on this agent being enabled |

Shipped rows:

```text
claude|Claude Code|claude|always|false|
codex|Codex CLI|codex|optional|true|.codex/config.toml
```

The block also contains `SHARED_AGENT_DESTINATIONS=(".agents/skills")` (gated on any enabled `reads_shared` agent) and `AI_PROFILE_LEGACY_VALUES=("claude-main" "codex-main" "dual")`. `agents.sh` additionally holds `SHARED_AGENT_ASSETS_SOURCE="codex"`, the flavor directory that physically holds the shared sources. That constant sits outside the parity block because refresh does not need it.

**Selection** (JSON emitted by the resolver; internal, never persisted as-is):

```json
{"primary":"codex","review":"none","installed":["claude","codex"],
 "ai_profile":"codex-main","codex_enabled":true,
 "primary_display":"Codex CLI","review_display":"Manual review","dual":false}
```

Invariants: `primary ∈ installed`. `review == "none"` or (`review ∈ installed` and `review ≠ primary`). Every `install == always` id is in `installed`. `installed` is in definition order. `ai_profile` is always a legacy value. `codex_enabled == ("codex" ∈ installed)`.

**Profile and manifest keys** (additive, both files):

| Key | Type | Notes |
| --- | --- | --- |
| `primary_agent_id` | string (agent id) | |
| `review_agent_id` | string (agent id or `"none"`) | `"none"` = no configured external reviewer |
| `installed_agents` | array of agent ids | Definition order. Includes every `always` agent |

The complete legacy↔new table is in Data Flow §2.

## Data Flow

### 1. Option resolution (scaffold)

`parse_arguments` only collects inputs: `AI_PRIMARY_REQUESTED` / `AI_REVIEW_REQUESTED` (empty = unspecified), `AI_PROFILE` + `AI_PROFILE_SET`, and `AI_INSTALL_REQUESTED+=(<id>)` for every `--<id>` whose id is an `optional` agent. `--codex` is therefore no longer a dedicated branch: it is the generic install flag for `codex`, and #336's `--agy` comes for free. `validate_argument_combinations` calls the resolver once in a subshell, so errors are reported before any prompt. The final resolution runs after `prompt_agent_selection` and is applied with `apply_agent_selection`. Rules (full decision tree in [flowchart.md](./flowchart.md)):

1. **Identifiers.** `--primary` must be a known id. `--reviewer` must be a known id or `none`. Otherwise exit 1 with `Unknown agent '<x>' for --primary (valid: claude, codex)` (or `… --reviewer (valid: claude, codex, none)`).
2. **Implied installation.** `installed = {always agents} ∪ install flags ∪ {primary} ∪ {reviewer unless none}` (FR-2).
3. **Same agent twice.** If primary equals reviewer, exit 1 with `--primary and --reviewer name the same agent '<id>'; choose a different reviewer or --reviewer none`.
4. **Defaults.** An unspecified primary is `claude` (the first `always` agent). An unspecified reviewer is the *default reviewer*: the first agent in definition order that is in `installed` and is not the primary, else `none`. This single rule reproduces every legacy display mapping: `claude-main` without Codex gives `none` ("Manual review"), `claude-main` with Codex gives `codex`, and `codex-main` gives `claude`.
5. **Legacy profile.** `--ai-profile claude-main` fixes the primary to `claude`. `codex-main` fixes the primary to `codex`, which implies Codex is installed. The reviewer is then the default reviewer (step 4). `dual` fixes the legacy dual selection (see §2). With `--ai-profile`, an explicit `--primary` / `--reviewer` is accepted only if it restates exactly what the profile resolves to. Any other value is rejected with `--ai-profile <p> implies primary '<a>' and reviewer '<b>'; remove --primary/--reviewer or make them agree`. With `dual`, any `--primary` / `--reviewer` is rejected: `dual is a legacy profile and cannot be combined with --primary/--reviewer` (accepted decision 4).
6. **Install flags never contradict.** `--codex` only adds `codex` to `installed`. It changes roles only through the default-reviewer rule, so `--codex` alone ≡ `--primary claude --reviewer codex`, while `--codex --reviewer none` is a valid role-less install.
7. **Legacy projections.** `ai_profile` = `dual` for legacy dual, else `codex-main` if the primary is `codex`, else `claude-main`. `codex_enabled` = `codex ∈ installed`. `primary_display` = display name of the primary (dual: `Claude Code + Codex CLI`). `review_display` = display name of the reviewer, `Manual review` for `none`, or `Cross-agent review` for dual.

### 2. Legacy ↔ new mapping (every valid selection in the #335 agent set)

| # | Selection (primary, reviewer, installed) | Legacy invocation(s) | New invocation(s) | `ai_profile` | `primary_agent` | `review_agent` | `codex_enabled` | `primary_agent_id` | `review_agent_id` | `installed_agents` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | claude, none, {claude} | *(none)*, `--ai-profile claude-main` | `--primary claude`, `--reviewer none`, both | `claude-main` | `Claude Code` | `Manual review` | `false` | `claude` | `none` | `["claude"]` |
| 2 | claude, codex, {claude, codex} | `--codex`, `--ai-profile claude-main --codex` | `--primary claude --reviewer codex`, `--reviewer codex` | `claude-main` | `Claude Code` | `Codex CLI` | `true` | `claude` | `codex` | `["claude","codex"]` |
| 3 | claude, none, {claude, codex} | *not expressible* | `--codex --reviewer none` | `claude-main` | `Claude Code` | `Manual review` | `true` | `claude` | `none` | `["claude","codex"]` |
| 4 | codex, claude, {claude, codex} | `--ai-profile codex-main` (± `--codex`) | `--primary codex`, `--primary codex --reviewer claude` | `codex-main` | `Codex CLI` | `Claude Code` | `true` | `codex` | `claude` | `["claude","codex"]` |
| 5 | codex, none, {claude, codex} | *not expressible* | `--primary codex --reviewer none` | `codex-main` | `Codex CLI` | `Manual review` | `true` | `codex` | `none` | `["claude","codex"]` |
| 6 | dual (legacy) | `--ai-profile dual` (± `--codex`) | *none (dual is not generalized)* | `dual` | `Claude Code + Codex CLI` | `Cross-agent review` | `true` | `claude` | `none` | `["claude","codex"]` |

Notes on the table:

- **Rows 3 and 5.** These are the selections the legacy enum cannot express. They get the nearest legacy projection (`claude-main` / `codex-main`), with `review_agent: "Manual review"`. `codex-main` + `Manual review` is a new combination of legacy values, but every pre-#335 consumer reads the two fields independently (see the next note), so the combination is harmless.
- **Row 6 (dual ids).** `primary_agent_id: "claude"` and `review_agent_id: "none"` are chosen so that a consumer that does not special-case dual still behaves as today: no single configured reviewer, so `/review` resolves by availability, which is exactly what `Cross-agent review` produced. Row 6 and row 3 therefore carry **identical identifier keys**. They differ only in `ai_profile` (`dual` vs `claude-main`). Dual is never recoverable from the identifier keys alone. Every reader, both setup read-back (§3) and the agents reading the shared texts (§7), must read `ai_profile` together with the ids and check `dual` first.
- **What a pre-#335 consumer does with each row.**
  - The *old `refresh-assets.sh`* sees a valid `ai_profile` in every row, so it never warns. It enables Codex for rows 4–6 through `codex-main`/`dual`, and for rows 2–3 through the manifest's `codex_enabled` or `.codex/config.toml`. It leaves row 1 without Codex. That matches the installed set in every row (NFR-2).
  - An *old `/review` skill* (before the first refresh) reads `review_agent`. Row 2 gives `Codex CLI` (codex), row 4 gives `Claude Code` (Claude native), and rows 1/3/5/6 give a non-agent string, so it falls to `command -v codex`, which is the same as the new ladder's rung 3.
  - An *old `setup.sh`* accepts the manifest, because `manifest_options_valid` ignores unknown keys and every legacy value stays legal. It loads the Codex plugin when `codex_enabled`. Its staging render of display names touches only manifest-excluded files.

### 3. Reading a selection back (maintenance)

`populate_setup_state_from_manifest` and `stage_render_placeholders` use the source order below. Each step is used only if it yields a valid selection. Every step evaluates **one object as a whole**: the identifier keys and the `ai_profile` of the same object.

1. `agent_selection_from_options(scaffold_options)`, when the manifest has identifier keys.
2. `agent_selection_from_options(profile)` on the target's `.tarnished/agent-profile.json`, when it has rendered identifier keys. This covers a manifest written by an older `--create-manifest`, which carries only legacy keys, in a project whose profile has ids.
3. `agent_selection_from_legacy(scaffold_options.ai_profile // profile.ai_profile // "claude-main", codex_enabled // .codex/config.toml exists)`.

**`agent_selection_from_options` contract** (the same words in api-spec.md and flowchart.md): it reads the identifier keys together with `ai_profile` from the same object. When the identifier keys are present, rendered, valid and consistent with `ai_profile`, they give `primary`, `review` and `installed`, and `ai_profile == "dual"` additionally restores the dual selection. When they are absent or unrendered, the legacy keys are used. When they are present but invalid or inconsistent, it returns 1.

- **Present.** All three identifier keys must be present together, or none of them. A subset counts as invalid.
- **Restoring dual.** This sets `dual: true` and `ai_profile: "dual"`, plus the displays `Claude Code + Codex CLI` / `Cross-agent review`. `primary`, `review` and `installed` keep the id values. Rows 3 and 6 therefore read back as different selections, and each round-trips to itself.
- **Consistency with `ai_profile`.** This applies only when `ai_profile` is present in the same object. `ai_profile` must equal the legacy projection of the ids (design §1 step 7). `dual` is admitted only for row-6-shaped ids. Concretely:
  - `dual` requires primary `claude`, reviewer `none` and `codex` ∈ installed;
  - `codex-main` requires primary `codex`;
  - `claude-main` requires primary ≠ `codex`.
  
  These facts are frozen legacy-projection knowledge in `agents.sh`. They are not an enum site: #336's `agy` projects to `claude-main` under the existing "otherwise" branch.

**`ai_profile: "dual"` with ids that are not row 6's.** No setup path writes this, so it can only come from a hand edit.

- **In the manifest.** `manifest_options_valid` calls `agent_selection_from_options` whenever identifier keys are present, so the consistency rule has one implementation. The manifest is rejected with exit 1, "Invalid manifest scaffold options". The same applies to unknown languages.
- **In the profile.** Setup warns `agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields` and falls through to step 3. `agent_selection_from_legacy("dual", …)` gives the dual selection, so the legacy field that pre-#335 consumers read wins. The same fall-through resolves any other inconsistency, such as `codex-main` with primary `claude`, in favour of `ai_profile`.
- **In refresh.** Refresh does not check consistency. Its gating is a union of evidence, and both readings can only add capability.

Identifier keys that are present but invalid (wrong type, unknown id, a broken invariant) are rejected by `manifest_options_valid` (exit 1, "Invalid manifest scaffold options", consistent with unknown languages). In a profile they are treated as absent with the warning above, because the profile is hand-editable. An unrendered `{{…}}` value counts as absent. Identifier keys win over display strings when both are present and disagree, because display strings are informational. They do not win over `ai_profile`, as described above.

Every consumer of the re-derived selection uses it as a whole, with no separate derivation: the summary, banner, staging render, `--create-manifest` inference and `--upgrade` manifest rewrite. Dual therefore survives each of these paths.

`infer_scaffold_options` (scaffold-time manifest and `--create-manifest`) emits the legacy keys exactly as today: `ai_profile` from the profile, `codex_enabled` from `.codex/config.toml` presence. At root scope it also emits the three identifier keys. They are taken from the profile when `agent_selection_from_options(profile)` accepts it, and otherwise from the legacy mapping of the profile's `ai_profile`. The emitted ids are therefore always consistent with the emitted `ai_profile`, and `--create-manifest` can never write a manifest that `manifest_options_valid` rejects. Module-scope options (`single_lang` set) omit the identifier keys: agents are a root concern, and module manifests today carry only the inferred legacy defaults.

### 4. Shared asset installation (scaffold)

`codex/plugin.sh::plugin_copy` copies `.codex/`, then calls `install_shared_agent_assets "$target_dir" codex "${PLUGIN_DIR}/.."`. `plugin_post_copy` keeps the settings merge, `setup_codex.sh`, the `# Codex CLI Setup` block and the `# Codex CLI (track shared config only)` block, then calls `ensure_shared_agent_gitignore "$target_dir" codex`. The `.agents` block therefore still follows the `.codex` block, exactly as today. The helper copies `${templates_root}/codex/AGENTS.md` → `AGENTS.md` (`copy_with_confirm`) and `${templates_root}/codex/.agents/skills` → `.agents/skills` (`mkdir -p` + `copy_dir_with_confirm`). It records `SHARED_AGENT_ASSETS_TARGET=<target>` so that a second consuming agent in the same run (#336) copies nothing. Both paths are in `MANIFEST_EXCLUDE_GLOBS`, so manifests are unchanged. `replace_placeholders` already renders `AGENTS.md`.

### 5. Refresh gating (container start, `--refresh`, root `--upgrade`)

`refresh-assets.sh::main` computes the enabled set once, then skips any catalog row whose `dst` equals or lies under (a) a `destinations` entry of an agent that is not enabled, or (b) a `SHARED_AGENT_DESTINATIONS` entry when `shared_assets_enabled` is false. This is the same row shape that the current `codex_selected` check skips, so custom mappings behave identically.

`agent_enabled <id>` is a union of positive evidence. It never subtracts, because the purpose is to keep installed capabilities:

1. `always` agents are enabled.
2. Profile (ordinary file, valid JSON object): `installed_agents` contains the id, or `primary_agent_id` / `review_agent_id` equals it (ignoring unrendered or malformed values, and ignoring ids this updater does not know).
3. Manifest `scaffold_options`: the same three keys.
4. Any of the agent's `destinations` exists in the project (for Codex, `.codex/config.toml`; identical to today's file check).
5. **Frozen legacy rules (Codex only).** The profile's `ai_profile` ∈ {`codex-main`, `dual`}. The manifest has `codex_enabled == true`. When the profile has no identifier keys (pre-#335 shape) or is absent, `.agents/skills` exists.

`shared_assets_enabled` holds when any enabled agent has `reads_shared == true`, or when `.agents/skills` exists (keep the installed capability).

The profile validity check and its warning text are unchanged: `ai_profile` must be one of the legacy values. New keys add type checks. For a pre-#335 project, both gates reduce to today's single `codex_selected` boolean, so it refreshes exactly as before. For a post-#335 project, `.agents/skills` presence no longer implies Codex, which is what lets an `agy`-only project (#336) keep `.agents/skills` without receiving `.codex/config.toml`.

### 6. Reviewer resolution (`/review`)

Phase 2 of `.claude/skills/review/SKILL.md` becomes the following. Rows are listed in [api-spec.md](./api-spec.md) §Reviewer table.

1. **Explicit flag.** Use the row that declares the flag. If an external row's availability check fails, stop with that row's unavailable hint. `--codex`, `--builtin` and `--claude` keep their exact behavior.
2. **Configured reviewer.** Resolve `roles.external-reviewer.agent`. A value of `review` resolves to `review_agent_id`. If that is absent or unrendered, resolve the legacy `review_agent` display string through the fixed legacy table: `Codex CLI`→codex, `Claude Code`→claude, `Manual review`/`Cross-agent review`→no configured reviewer. A concrete id is used directly. Use the reviewer when all three hold:
   - a row exists for it;
   - it differs from the primary agent *as resolved by the role rule (§7)*, which in `dual` is the active session's agent;
   - its availability check passes in the current session.
3. **Any available external row** whose id is not the active session's agent, in table order. From a Claude Code session this is `command -v codex`, unchanged. The "not the active session" clause only excludes a CLI from reviewing its own session's work. The `.agents` projection never had this rung at all.
4. **Fallback.** In a Claude Code session, the Claude row's `code-reviewer` subagent, marked as a fallback. In any other session, a fresh-context read-only reviewer subagent when permitted, otherwise inline review labelled self-review. That is the current `.agents/skills/review` step 5, unchanged.

The Claude row is `native`. Its availability is "the current session is Claude Code", so it is never selected from a non-Claude session, because no headless Claude invocation exists.

**New-shape dual profile, evaluated from both sessions** (`ai_profile: dual`, `primary_agent_id: claude`, `review_agent_id: none`, default `roles`):

| Session | Rung 2 | Rung 3 | Result | Pre-#335 behavior (`review_agent: "Cross-agent review"`) |
| --- | --- | --- | --- | --- |
| Claude Code | `review` → `none`, so no configured reviewer | `codex` ≠ session (`claude`) → `codex exec` if `command -v codex` | Codex CLI review, else `code-reviewer` fallback | Same: `Cross-agent review` is not an agent, so `command -v codex`, else `code-reviewer` |
| Codex CLI | `review` → `none`, so no configured reviewer | `codex` is the session, so skipped. No other external row | fresh-context read-only subagent, else labelled self-review | Same: `.agents/skills/review` step 4 finds no agent in `Cross-agent review` and goes to step 5 |

**Hand-edited dual profile with an explicit reviewer id.**

- `roles.external-reviewer.agent: "codex"`:
  - From a Claude session, codex ≠ the session's primary (`claude`), so Codex reviews.
  - From a Codex session, codex equals that session's primary, so rung 2 rejects it. Rung 3 skips self, giving the fallback. The old text ("distinct from the current primary agent", with primary "Claude Code + Codex CLI") was ambiguous here. The new rule is deterministic and never has a CLI review its own session.
- `"claude"`:
  - From a Claude session, the reviewer equals the primary, so it is rejected and Codex reviews via rung 3.
  - From a Codex session, the Claude row is not available, so the fallback runs.

**Non-dual profiles**: the primary is `primary_agent_id`, or the legacy display. The active-session clause changes nothing for Claude sessions. For Codex sessions it only removes a rung the `.agents` projection never had.

Model and effort come from the chosen row's source column (Codex: `ISSUE_WORKTREE/.codex/config.toml`, `default` when unset). The artifact label comes from the row's label column. For Codex the command and label are byte-for-byte today's (FR-7 acceptance). `.tarnished/workflows/review.md` states the same four rungs agent-neutrally and points at the table. `.agents/skills/review/SKILL.md` points at the contract and the table. The three levels change in the same commit.

### 7. Role rule: which role an agent holds (shared texts)

Every agent that reads the shared texts must work out, from the profile alone, whether it is the primary agent. Today the rendered `AGENTS.md` says "If Codex CLI is the primary agent" next to `Primary agent: Claude Code + Codex CLI` (dual), and a Codex session reads that as "Codex is primary". A neutral text that compared `primary_agent_id` alone would make a Codex session in a dual project a reviewer. The **role rule** below replaces both forms. It is written once, verbatim, as the canonical text:

> **Which role you hold.** Your agent id is the name of your CLI command (`claude`, `codex`, …). Read `.tarnished/agent-profile.json`, then apply the first rule that matches:
>
> 1. `ai_profile` is `dual`: you are the primary agent, whichever installed agent you are. The session the user is driving runs the lifecycle, and its review comes from a different agent or a fresh context. Check this before the identifier keys.
> 2. `primary_agent_id` is present and rendered: you are the primary agent if it equals your id. You are the configured review agent if `review_agent_id` equals your id.
> 3. Otherwise, for a profile written before identifier keys existed, map `primary_agent` and `review_agent` through the legacy table, then apply rule 2 to the result. The legacy table maps `Claude Code` to `claude` and `Codex CLI` to `codex`. `Claude Code + Codex CLI` means rule 1. `Manual review` and `Cross-agent review` mean no configured review agent.
> 4. Otherwise (the profile is absent or unreadable, or its values are still unrendered `{{…}}` placeholders), the binding is unknown. Act as the primary agent for what the user asks.
>
> The primary agent drives the full lifecycle. Every other agent, whether the configured review agent or an installed agent without a role, focuses on independent review. It does not take over implementation unless the primary agent or the user explicitly asks it to apply fixes. In every case the user's requested scope comes first.

Where it lives (all in the same commit; FR-6, FR-8):

| Text | Refresh status | What it carries |
| --- | --- | --- |
| `.tarnished/workflows/README.md` (template + workspace mirror) | refreshed | The canonical text, as a "Which role you hold" section beside the existing role-binding paragraph |
| `.agents/skills/flow/references/execution.md` | refreshed | The canonical text verbatim, so a `.agents` reader has it without a second hop |
| `templates/codex/AGENTS.md` | copy-once | The canonical text verbatim, replacing "If Codex CLI is the primary agent …" / "If Codex CLI is the review agent …". `AGENTS.md` must be self-sufficient because an ad-hoc session never receives a prompt, the same rationale as the Review Criteria restatement. The `Profile` / `Primary agent` / `Review agent` lines and their placeholders stay |
| `.agents/skills/review/SKILL.md` step 4 | refreshed | "distinct from the primary agent as resolved by the role rule in `execution.md` (in `dual`, the active session's agent)", plus the rung-3 and fallback wording of §6 |
| The other five `.agents/skills/*/SKILL.md` | refreshed | No change for the rule. None of them states a primary/reviewer rule; they point at `execution.md` |
| `.tarnished/workflows/review.md` | refreshed | Rung 1 "distinct from the primary agent (role rule; in `dual`, the active session's agent)"; rung 2 "not the active session's agent" |
| `.claude/skills/_shared/delegation/SKILL.md` | refreshed | `"primary"` / `"review"` resolve through the role rule: in `dual`, `"primary"` is the active dispatcher (the existing dual model rule is kept); otherwise `primary_agent_id` / `review_agent_id`; then the legacy display table. The resolution table gains the identifier-key and dual rows |
| `templates/claude/CLAUDE.md` | copy-once | "When Claude Code is the primary agent …" becomes "When Claude Code holds the primary role under the role rule in `.tarnished/workflows/README.md` (in a `dual` profile it always does) …" |

The three verbatim copies (README, `execution.md`, `AGENTS.md`) sit between `<!-- role-rule:start -->` and `<!-- role-rule:end -->` comment lines. `tests/agent_definition.bats` asserts that the spans are byte-identical. That is a parity check, like the definition block, not a wording assertion. The rule names no vendor list, so #336 does not edit it.

How each project shape resolves:

- **New-shape dual.** Rule 1 applies, so both Claude and Codex sessions are primary, as today.
- **New-shape non-dual.** Rule 2 applies, which is equivalent to today's display comparison.
- **Pre-#335 project after refresh.** Its copy-once `AGENTS.md` and `CLAUDE.md` keep the old rendered sentences. The refreshed `execution.md`, `README.md` and `review.md` reach the same answer through rules 1 and 3, so the old and new texts never disagree.
- **Unrendered Tarnished workspace profile.** Rule 4 applies. Today no `.agents` text states a rule for this case, and the workspace's own root `AGENTS.md` (not a mirror) already says to implement when the user asks, so behavior is unchanged.

## Error Handling

All shell errors follow the existing style: `print_error` and exit 1 at CLI validation; `print_warning` and return 0 in plugin helpers; `warn` and exit 0 in `refresh-assets.sh` (FR-5 invariant untouched; no new `exit 1` path). The complete list is in [api-spec.md](./api-spec.md) §Error Handling. Summary:

| Situation | Behavior |
| --- | --- |
| Unknown id / `--primary none` / missing value | exit 1, message lists valid ids from the definition |
| Primary = reviewer | exit 1 |
| `--ai-profile` contradicts `--primary`/`--reviewer`; `dual` with either | exit 1 |
| `--primary`/`--reviewer`/`--<agent>` with `--upgrade`, `--create-manifest`, `--refresh` | exit 1 (same messages as today's `--ai-profile`/`--codex` rejections, generalized) |
| Any of them against an existing Tarnished project | existing "scaffold flags" guidance (`scaffold_flags_supplied` counts them) |
| Any of them in `--add-module` | warning "ignored in add-module mode", values reset (as `--codex`/`--ai-profile` today) |
| Manifest identifier keys invalid | `manifest_read` / `manifest_write` reject ("Invalid manifest scaffold options") |
| Manifest identifier keys inconsistent with `ai_profile` (e.g. `dual` with non-row-6 ids), or only some of the three present | `manifest_read` / `manifest_write` reject ("Invalid manifest scaffold options") |
| Profile identifier keys invalid or inconsistent with `ai_profile` | setup: warning `agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields` + fall back to the legacy keys (so `ai_profile` wins, including `dual`); refresh: wrong types give the same warning text as today ("invalid agent profile; preserving installed capabilities") + evidence chain; inconsistency is not checked by refresh |
| Agent plugin missing for an installed optional agent | `print_warning "<Display> plugin not found, skipping"` (as today for Codex) |
| Shared-asset source missing | `install_shared_agent_assets` warns and returns 0 |
| `replace_placeholders` receives a non-id in the id arguments | `print_error`, return 1 (fail closed, like the newline guard) |

## Implementation Notes

### D1 — Form and home of the agent definition (FR-1)

**Decision.** Use a Bash record array in a new leaf library, `scripts/lib/agents.sh`, sourced by `common.sh` after the `print_*` helpers. This keeps it at the library layer: `setup.sh`, `manifest.sh` and the `common.sh` helpers that plugins call can all reach it, and `setup.sh → common.sh → plugin.sh` stays one-way, because plugins only call `common.sh` functions. The table, `SHARED_AGENT_DESTINATIONS` and `AI_PROFILE_LEGACY_VALUES` sit between `# >>> agent definition >>>` / `# <<< agent definition <<<` markers. `refresh-assets.sh` (template and workspace copies, already byte-identical under `verify-mirrors.sh`) carries the same marked block.

**Remaining duplicates and their tests.**

- `refresh-assets.sh` marked block. `tests/agent_definition.bats` extracts both marked blocks and requires them to be byte-identical.
- The reviewer table in `review/SKILL.md`. It is a different definition (FR-7), but its ids must be known agents. The same test parses the table's first column and checks each id with `agent_is_known`.
- Default `refresh.json` `dst` values for agent-owned and shared destinations. The test requires each `destinations` / `SHARED_AGENT_DESTINATIONS` entry to exist as a `dst` in `templates/agent-workflows/.tarnished/refresh.json`. Coverage by `MANIFEST_EXCLUDE_GLOBS` is already tested.
- Each `optional` agent's template. The test requires `templates/<id>/plugin.sh` to exist with `plugin_name` = id.

Nothing else enumerates agents. In particular, `manifest_options_valid` gets `--argjson ids "$(agent_ids_json)"`, help and error texts are generated, and `--codex` stops being a dedicated `case` branch.

**Rejected.**

- *JSON data file (`scripts/lib/agents.json`) read through `jq`.* `refresh-assets.sh` runs in projects that have no `scripts/lib`, so a duplicate would remain anyway. Bash records follow the existing `AVAILABLE_LANGUAGES` style and allow a plain textual parity diff.
- *Having `refresh-assets.sh` read the definition from the upstream source checkout at runtime.* Sourcing distribution code at container start widens the trust boundary of a script that today reads only data from the source. Older `--target-version` refs lack the file, so a built-in fallback, which is a duplicate again, would be required.
- *Defining the list inside `setup.sh`.* `manifest.sh` and the `common.sh` helpers would then depend upward on `setup.sh`.

### D2 — Profile and manifest schema (FR-4)

**Decision.** Three additive keys with identical names in both files: `primary_agent_id`, `review_agent_id` (an id or `"none"`) and `installed_agents` (array). Template lines are inserted after `review_agent`:

```json
  "primary_agent_id": "{{AI_PRIMARY_AGENT_ID}}",
  "review_agent_id": "{{AI_REVIEW_AGENT_ID}}",
  "installed_agents": ["{{AI_INSTALLED_AGENTS}}"],
```

`installed_agents` is written as a JSON array whose single unrendered element is the placeholder. The unrendered template, which is also the workspace mirror, therefore stays valid JSON. Consumers treat the `{{…}}` element as absent. `replace_placeholders` substitutes the placeholder with the pre-quoted fragment `claude", "codex`, built only from definition-validated ids, so the rendered line is `"installed_agents": ["claude", "codex"],`. `replace_placeholders` gains three optional positional arguments: `primary_agent_id` (default `claude`), `review_agent_id` (default `none`) and `installed_agents` as a space-separated list (default `claude`). Each id is validated with `agent_is_known` (`none` is also allowed for the reviewer). Callers that pass five arguments keep today's rendering, plus the defaults.

`ai_profile` is never extended. It is always a legacy projection (§Data Flow 1, rule 7), because pre-#335 `setup.sh` validates it in `manifest_options_valid`, and pre-#335 `refresh-assets.sh` warns on any other value. `codex_enabled` stays and equals `codex ∈ installed_agents`.

**Rejected.**

- *A nested `agents: {primary, review, installed}` object.* The profile is flat today, and a nested object complicates placeholder rendering and the role-resolution prose for no gain.
- *JSON `null` for "no reviewer".* `null` cannot be produced by rendering a quoted placeholder, and the CLI token is already `none`.
- *Space-separated string for the installed set.* Membership tests would be string-based in every consumer, including `jq` in `refresh-assets.sh`.
- *Re-rendering the profile with `jq`.* That would reformat every existing byte and break FR-3.
- *Writing new `ai_profile` values such as `claude-solo`.* Older updaters would print the invalid-profile warning, and older `setup.sh` would reject the manifest.

### D3 — CLI contract (FR-2, FR-3, FR-5)

**Rules.** See Data Flow §1 for the full rules. The key choices:

- **`--codex` (and generic `--<id>`) is an install flag, not a role alias.** Today `--ai-profile codex-main --codex` is accepted, so `--codex` already means "install Codex", and the reviewer role arises from `claude-main`'s default. Accepted decision 2 (side-by-side installs) and #336 FR-1 ("`--agy` installs it") need the same meaning.
- **`--reviewer none` means "no configured external reviewer".** The profile gets `review_agent: "Manual review"` and `review_agent_id: "none"`. `/review` skips rung 2 and resolves by availability, then the Claude-native fallback, exactly as `Manual review` does today. It does not forbid review.
- **`--ai-profile` is strict.** `--primary` / `--reviewer` may only restate what it resolves to, and `dual` combines with neither.
- **Interactive flow.** `prompt_agent_selection` runs only on a TTY, outside add-module mode, when none of `--ai-profile` / `--primary` / `--reviewer` was given. That is the same skip rule as today's `AI_PROFILE_SET`. It shows two menus built from the definition:
  - "Select primary agent" lists every agent, with default 1 = `claude`.
  - "Select external reviewer" lists `None` followed by every agent other than the chosen primary. The pre-selected default is the default-reviewer rule applied to {always agents} ∪ install flags ∪ {primary}.

  Pressing Enter twice yields claude/none. With `--codex` it yields claude/codex, the same as today's option 1 with `--codex`. An invalid entry warns and uses the default, as today. `dual` is no longer offered interactively: it stays reachable through `--ai-profile dual` (accepted decision 4).
- **Non-TTY.** Defaults as above. This yields today's results for every legacy flag set.
- **Add-module.** `--primary`, `--reviewer`, `--ai-profile` and every `--<id>` print the existing style of warning and are reset. The root agent assets were installed by the original init.
- **`--upgrade` / `--create-manifest` / `--refresh`.** All new options are rejected like `--ai-profile` / `--codex` today, because the manifest or profile records the selection. `scaffold_flags_supplied` counts them, so an existing project gets the "use --refresh / --add-module" guidance.

**Summary and banner.**

- The summary replaces `Codex CLI: <bool>` with `Installed agents: Claude Code, Codex CLI` and keeps the `AI Profile`, `Primary Agent` and `Review Agent` lines.
- The banner keeps `AI workflow profile` / `Primary` / `Review`.
- The banner prints the `.agents` skills line only when an installed agent reads shared assets: `.agents skills (Codex CLI): issue → design → implement → review → pr`. Today it prints `Codex workflow: $issue …` unconditionally, which is wrong for projects without Codex. The `$`-prefixed invocation syntax is Codex-specific and moves to `execution-codex.md`.
- These are console output only, not part of the generated tree.

**Help.** The static heredoc documents `--primary <agent>`, `--reviewer <agent|none>` and `--ai-profile` (marked legacy, with its mapping). A generated "Available Agents" section lists `id — display name` and `--<id>  Install <display> (optional agent)` for each optional agent. `show_interactive_mode_error` lists `--primary`, `--reviewer` and the generated install flags.

**Rejected.**

- *`--codex` as a strict alias for `--primary claude --reviewer codex`, so that `--codex --reviewer none` would be an error.* This contradicts today's acceptance of `--ai-profile codex-main --codex` and makes #336's `--agy` inconsistent with `--codex`.
- *Treating `--ai-profile` as a default that new options override silently.* FR-3 requires contradictions to be rejected.
- *Keeping `dual` in the menu.* The issue replaces the fixed menu, and dual is not generalized.

### D4 — Ownership of shared `.agents/skills` + `AGENTS.md` (FR-6, NFR-2)

**Decision: keep `templates/codex/.agents/skills` and `templates/codex/AGENTS.md` where they are.** Change who installs them and how they are worded, not where they live. A relocation to, for example, `templates/agent-workflows/.agents/skills` was analysed concretely:

- **(a) Project with `use_default_managed_paths: true`, current or older installed updater.** The catalog is read from the upstream source, so the row's `src` changes. Every `.agents/skills/*` entry in `refresh-state.json` is bound to the old mapping, and `reconcile_file` sees `.mapping != $mapping`. It reports "changed mapping … preserve previous ownership" and returns without installing or recording. The skills are never updated again, with a warning on every container start. No file is lost, but the always-latest guarantee is permanently broken for every Codex project. Fixing it would need a mapping-alias concept in refresh state, which is new capability beyond this restructuring.
- **(b) Project with explicit mappings naming `templates/codex/.agents/skills`.** After relocation that `src` is absent at the upstream commit, `git ls-tree` is empty, and `removal_proven=true`. Every unchanged upstream-origin `.agents/skills/*` file is **deleted** as a verified upstream disappearance. This is precisely what NFR-2 forbids. Keeping a duplicate copy at the old path would avoid the deletion, but it is a second source that must be kept identical forever, and case (a) would still freeze.
- **(c) Older installed `refresh-assets.sh`.** It has the same algorithm, so (a) and (b) apply identically. It cannot be patched retroactively.
- **`refresh-legacy.json`.** Its `managed_path_catalogs` only drive one-time adoption of `use_default_managed_paths` for exactly-recognized legacy configs. Adding the relocated catalog there would not change (a) or (b): state entries, not configs, carry the old `src`.

Because relocation cannot be made safe within scope, the path stays. The default catalog, `MANIFEST_EXCLUDE_GLOBS`, the workspace `refresh.json` and `refresh-legacy.json :: managed_path_catalogs` are all unchanged. That keeps NFR-2 trivially satisfied and NFR-3's sync invariant untouched.

**Gaining assets without Codex (#336).** The `templates/codex` plugin no longer owns the shared assets. Two `common.sh` helpers do, `install_shared_agent_assets <target> <agent_id> <templates_root>` and `ensure_shared_agent_gitignore <target> <agent_id>`. Every agent plugin calls them unconditionally with its own id, and the definition's `reads_shared` column decides whether anything happens (the `apply_zed_assets` pattern: one call, no conditional in the plugin). A run-scoped guard means a project with both Codex and `agy` installs the files once. The gitignore block's marker `# Codex Agent Skills (track shared workflow skills)` is kept verbatim (NFR-4, AGENTS.md §3), and the first caller writes it. Codex calls it after its `.codex` block, which preserves today's `.gitignore` byte order. The `agy` plugin therefore never copies `../codex/...` itself, and neither plugin double-owns anything. On refresh, `.agents/skills` follows the shared gate, so an `agy`-only project keeps it current without Codex.

**Text split.**

- *`execution.md`.* It keeps the shared rules: scope and continuity, the erd lookup in `.tarnished/workflows/erd.local` → `erd`, capability-level tool mapping (read/search, edit, shell, subagent), the role rule (Data Flow §7, verbatim) and role-override resolution through the delegation contract, independent review, verification and handoff. It gains a routing paragraph: identify yourself by your CLI command name, which is your agent id, and read `execution-<id>.md` in the same directory when it exists.
- *`execution-codex.md`.* It takes the Codex-specific part: the concrete translation (file reads + `rg`, patch tools, shell, collaboration tools), Codex session defaults from `.codex/config.toml`, Codex-native designer/executor inheritance, `$<skill>` invocation and the reserved slash namespace, and the `--dangerously-bypass-approvals-and-sandbox` note. The last two move out of `AGENTS.md`.
- *`AGENTS.md`.* The title becomes `{{PROJECT_NAME}} - Agent Guide`. The two sentences "If Codex CLI is the primary agent …" and "If Codex CLI is the review agent …" are replaced by the canonical role rule (Data Flow §7) verbatim, followed by the unchanged five-stage list and the `flow` line. Dual therefore keeps "whoever is running is primary" for every installed agent. "Codex Skill Compatibility" becomes "Lifecycle skills" (names and the read-the-SKILL.md fallback; vendor invocation syntax lives in `execution-<id>.md`), and "ad-hoc Codex session" becomes "ad-hoc agent session". It names no vendor list, so #336 does not edit it.
- *The six `SKILL.md` files.* "the Codex equivalent of …" becomes "the `.agents` projection of Claude Code's `/<name>`, read by every agent that loads `.agents/skills`". The execution pointer becomes "shared rules plus your agent's `execution-<id>.md`", and "Codex file reads" becomes "your agent's own file reads". Frontmatter `name:` and the trigger lists in `description:` are unchanged, apart from neutralizing "asks Codex" in `implement`. Codex discovery and invocation are therefore unaffected (FR-6 acceptance).
- *`openai.yaml`.* The six files stay byte-for-byte as they are, and they keep Codex-only UI metadata. They cannot move out of the shared tree: a separate mapping for them would overlap the `.agents/skills` destination (rejected by `valid_catalog`), and removing them from the source would delete them from Codex projects through the proven-removal rule. They are inert to other `.agents` readers. For example, `agy` reads `.agents/agents/`, not `.agents/skills/*/agents/`.

Existing projects receive the new skills and `execution-codex.md` through refresh, because new files under an existing mapping are installed. They keep their old copy-once `AGENTS.md`, which is project-owned. Its pointer to `execution.md` still resolves, and the Codex specifics it still carries remain accurate.

**Generalized `codex_selected`.** See Data Flow §5. Legacy evidence (`codex-main`/`dual`, `codex_enabled`, `.agents/skills` presence with a pre-#335 profile) is confined to one function labelled frozen.

**Residual risk (#336, documented in `docs/maintenance.md`).** An *older* updater (pre-#335) running in an `agy`-only project would treat `.agents/skills` presence as Codex and install `.codex/config.toml`. This cannot arise for projects scaffolded by post-#335 setup, which install the new updater. It cannot be fixed retroactively, and it keeps capabilities rather than removing them, which is the direction NFR-2 requires.

### D5 — Reviewer definition (FR-7)

The table lives in the operational spec, `.claude/skills/review/SKILL.md` Phase 2. Its columns are id, display, flags, kind (`external CLI` | `native`), availability check, invocation, model/effort source, artifact label, and the hint shown when the reviewer is unavailable. The Codex and Claude rows are written out in [api-spec.md](./api-spec.md) §Reviewer table. The Codex invocation and label cells are today's Phase 3A/3B text moved into the row. Phase 3A/3B/3C become "run the selected row's invocation" plus the Claude native procedure, which is unchanged. The `argument-hint` stays `[target_branch] [--codex|--claude|--builtin]`. It mirrors the table's flags column, and #336 appends `|--agy` alongside its row: a cosmetic second edit, not a ladder rung.

Identifier matching works through `review_agent_id` / `primary_agent_id` and the legacy display table, so old profiles resolve exactly as today. Rung 2 keeps "distinct from the primary agent", with the primary resolved by the role rule (Data Flow §7), so in `dual` it is the active session's agent. Rung 3 keeps "any available external CLI", including in projects where Codex is the primary, and skips only the active session's own CLI. The dual evaluation from both sessions is tabulated in Data Flow §6. Both sessions reproduce today's behavior. Flag mapping: `--codex` → codex row (exec), `--builtin` → codex row (built-in mode, never automatic), `--claude` → claude row (native).

A headless Claude invocation from a non-Claude session is **not** added. No such path exists today, and the issue does not ask for one. The `.agents` projection keeps "use a fresh-context read-only reviewer subagent when permitted, otherwise labelled self-review" for that case.

The three levels change in one commit: `review/SKILL.md` (table), `.tarnished/workflows/review.md` (neutral four-rung ladder and "the reviewer table in `.claude/skills/review/SKILL.md` lists availability, invocation and model source per reviewer"), and `.agents/skills/review/SKILL.md` (same pointer). `_shared/delegation/SKILL.md`'s `external-reviewer` model channel cell becomes "the selected reviewer row's source (Codex: `.codex/config.toml`)". Its role-binding text resolves `primary` / `review` through the role rule (Data Flow §7): `dual` first, then the identifier keys, then the legacy display table.

### D6 — Test strategy (FR-9)

The FR-3 phrase "identical apart from additive keys" cannot be read literally byte-for-byte across the whole tree. FR-6, FR-7 and FR-8 require rewording template files that every legacy invocation copies: `AGENTS.md`, `.agents/skills/**`, `.claude/skills/review/SKILL.md`, `CLAUDE.md`, and the updater itself. FR-3 is therefore read as *selection equivalence*. This reading was accepted in orchestrator review, and the issue's FR-3 acceptance text is amended to match. Selection equivalence means:

- the same file set,
- the same selection-derived content (profile legacy values, display strings in `CLAUDE.md` / `AGENTS.md`, plugins and `post.sh` / `.gitignore` blocks and their order, manifest legacy keys),
- byte-identical files wherever the template source did not change,
- differences limited to the FR-4 keys and the intentionally reworded templates.

That reading is asserted three ways:

1. **Durable equivalence (bats, `agent_selection.bats`).** Scaffold each legacy invocation and its new-option equivalent into two directories with the same project name, then compare with `diff -r`. The manifest is compared after deleting `created_at`. Pairs:
   - none ≡ `--primary claude --reviewer none`
   - `--ai-profile claude-main` ≡ none
   - `--codex` ≡ `--primary claude --reviewer codex` ≡ `--reviewer codex`
   - `--ai-profile claude-main --codex` ≡ `--codex`
   - `--ai-profile codex-main` ≡ `--primary codex` ≡ `--primary codex --reviewer claude` ≡ `--ai-profile codex-main --codex`
   - `--ai-profile dual --codex` ≡ `--ai-profile dual`
2. **Durable golden selection values.** For each legacy invocation, assert the pre-#335 values: the profile's four legacy keys and `roles` (exact JSON after deleting the three new keys), the `CLAUDE.md` / `AGENTS.md` profile lines, presence and absence of `AGENTS.md`, `.agents/skills/*/SKILL.md`, `.codex/config.toml` and `setup_codex.sh`, the `post.sh` marker order, the `.gitignore` marker order, and the manifest `ai_profile` / `codex_enabled`.
3. **One-off base comparison (implementation step, recorded in the PR).** Scaffold every legacy invocation with a `git worktree` of `c0dd635` and with the branch, then run `diff -r`. Every difference must be one of: the three profile lines, manifest version/commit/timestamp/new keys, or a file whose template source is in this branch's diff.

4. **Durable read-back round-trip (bats, `agent_selection.bats`), for every Data Flow §2 row 1–6.** For each row:
   1. Scaffold with the row's invocation and capture the resolver's selection JSON `S`.
   2. Assert that `agent_selection_from_options(<manifest scaffold_options>)` is exactly `S` (`jq -S` compare).
   3. Assert that `agent_selection_from_options(<rendered profile>)` is exactly `S`.
   4. Assert that `populate_setup_state_from_manifest` leaves `AI_PROFILE`, `AI_PRIMARY_AGENT`, `AI_REVIEW_AGENT`, `CODEX_ENABLED` and the three id globals equal to `S`'s fields.
   5. Assert that `--create-manifest` on the scaffolded project (after deleting the manifest) reproduces identical `scaffold_options`.

   Rows 3 and 6 are asserted to read back as *different* selections (`dual: false` vs `dual: true`). The read-back is also checked from the profile alone, using a legacy-shape manifest with the identifier keys deleted, so that source-order step 2 is covered.

Other tests:

- **Dual consistency.**
  - A manifest with `ai_profile: "dual"` and the row-2 or row-4 ids is rejected ("Invalid manifest scaffold options").
  - A manifest with only one or two of the three identifier keys is rejected.
  - A profile with `ai_profile: "dual"` and row-2 ids warns and reads back as the dual selection.
  - A profile with `codex-main` and primary `claude` warns and reads back as row 4.
- **Resolver and CLI.** Table-driven over every row in Data Flow §2, plus each error in api-spec §Error Handling, the prompt (TTY simulated with the existing harness, Enter/Enter and Enter with `--codex`), add-module warnings and maintenance-mode rejections.
- **Manifests (`manifest.bats`).** Both shapes are accepted. Invalid ids, a wrong-typed `installed_agents`, primary = reviewer and primary ∉ installed are rejected.
- **Parity (`agent_definition.bats`).** See D1, plus the role-rule spans (Data Flow §7).
- **Refresh (`refresh_assets.bats`).** A gating matrix over profile shape (none, legacy, new, unrendered, invalid) × evidence (manifest flag, `.codex/config.toml`, `.agents/skills`) asserting the skipped rows. Unknown ids are ignored. The existing "Codex assets follow profile capability" test stays green.
- **Pre-#335 fixture (`setup_maintenance.bats`, `setup_upgrade.bats`).**
  - Fixture construction: scaffold `--codex` and plain projects, strip the new keys so that the profile bytes equal pre-#335 rendering, drop them from the manifest, and install `tests/fixtures/refresh-assets.pre-335.sh` (verbatim `c0dd635` updater, hash asserted against the new `refresh-legacy.json` entry).
  - `--refresh`: profile bytes unchanged, Codex assets present iff Codex, updater migrated to current, no new keys written anywhere.
  - `--upgrade`: the staged plugin set includes Codex for the Codex fixture, and the manifest keeps legacy-shape options and still validates.
  - `--create-manifest` on the fixture: emits derived identifier keys.
- **Old updater against new profiles.** Run the fixture updater against projects scaffolded with each Data Flow §2 row. Codex destinations must be refreshed iff Codex is installed, and the output must not contain "invalid agent profile".
- **Plugins.** `plugin_tracking` / `plugin_idempotency` for Codex stay green with the helpers, and a new test checks that a second `install_shared_agent_assets` in one run copies nothing. `setup_mise_scaffold` asserts the post.sh order for rows 3 and 5.

### Edge cases

- `--primary claude --reviewer claude` → error. `--reviewer none --primary none` → error on the primary.
- `--primary codex --codex` → accepted (redundant). `--ai-profile codex-main --reviewer none` → contradiction.
- Manifest from an older `--create-manifest` (legacy keys only) in a project whose profile has ids → the profile ids win (§Data Flow 3).
- A hand-edited profile with `installed_agents` lacking `claude` → setup warns and falls back to legacy. Refresh is unaffected: Claude is `always`.
- A dual project (row 6) under `--upgrade`, `--refresh` and `--create-manifest` keeps `dual` in the manifest, summary and banner. Its identifier keys equal row 3's, and `ai_profile` distinguishes them (§Data Flow 3).
- A Codex session in a dual project reading the neutral `AGENTS.md` / `execution.md` is the primary under role rule 1. A Codex session in a row 3 project (Codex installed, no role) is a non-primary agent and focuses on review (§Data Flow 7).
- Workspace dogfooding: the workspace profile is unrendered, so it falls through to evidence (`.codex/config.toml`, `.agents/skills`), which is the same as today.
- The `refresh-assets.sh` change makes the `c0dd635` updater a shipped legacy version. Its hash (`sha256:dfdee22faf57865df68efbaf5d82f82bd4b2bedba81ebc8f8a3e80d5aef750a1`, commit `0860b09decdf69c80dcf4cc4487be7a1e160fc18`) is appended to `refresh-legacy.json :: helper_hashes`, so `setup.sh --refresh` migrates projects that lack a trusted manifest entry (NFR-1, AGENTS.md §6). #336 must do the same for this issue's updater.

### Performance

The resolver is called a handful of times per run (validation, final, staging). `jq` is already required. Refresh evaluates the enabled set once per invocation, not per row.
