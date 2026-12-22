# Data Model

This is the cumulative project-wide data model. Per-issue deltas may add or modify entries; this file is regenerated as a snapshot on every `/design` (NFR-1).

## Entities

| Entity | Defined in | Description |
| --- | --- | --- |
| `Config` | `src/config.rs` | Global CLI config (verbose flag, paths) |
| `ProjectConfig` | `src/project_config.rs` | `.github/project.yml` schema |
| `ProjectReference` | `src/project_config.rs` | `{owner, number}` for a single GitHub Project V2 |
| `LabelProjectConfig` | `src/project_config.rs` | Label-keyed project routing entry (#230) |
| `ScheduleDefaults` | `src/project_config.rs` | `{iteration, start, end}` defaults for schedule fields |
| `PrStatusConfig` | `src/project_config.rs` | `{on_open}` PR status mapping |
| `TagConfig` / `Config` (tag) | `src/tag_config.rs` | `versioning.yml` schema |
| `BranchPrefixes` | `src/tag_config.rs` | Internal canonical struct: `{major, minor, patch}` lists. Built from either Format A (legacy template) or Format B (canonical), via custom serde deserializer (#228) |
| `BumpType` | `src/tag_config.rs` / `src/version.rs` | `Major | Minor | Patch | Rc` |
| `GetIssueResponse` | `src/github/types.rs` | GitHub REST issue payload (incl. `labels`, #230) |
| `IssueLabel` | `src/github/types.rs` | `{name}` from issue labels payload |
| `ProjectV2` | `src/github/types.rs` | GraphQL project node info |
| `ModulesRegistry` (logical) | downstream `<project>/modules.json` (#263) | Monorepo module registry — `{ version, modules: [{ name, path, language, services }] }` |
| `Manifest` (logical) | downstream `<scope>/.tarnished-manifest.json` (#265) | Installed-baseline manifest of eligible runtime helper files for one upgrade scope (root or per-module) — `{ manifest_version, tarnished_version, tarnished_commit, created_at, scaffold_options, files: { path: "sha256:<hex>" } }` |
| `LifecycleDecision` (internal) | `scripts/lib/manifest.sh` (#265) | Pure enum used by `manifest_decide` to tag each file's upgrade outcome — `NOOP \| UPDATE \| SKIP_EDITED \| NEW \| SKIP_NEW_CONFLICT \| LEAVE_REMOVED \| PRUNE \| SKIP_USER_DELETED` |
| `RefreshConfig` (logical) | downstream `<project>/.tarnished/refresh.json` (#279) | Always-latest sync whitelist + overlay declaration — `{ schema_version, upstream: { repo_url, branch }, clone_dir, managed_paths: [{ src, dst, overlay }] }` |
| `ZedProjectSettings` (logical) | downstream `<project>/.zed/settings.json` (#323) | Zed project settings generated when Zed support is enabled — `terminal.shell`, `file_scan_exclusions`, `languages.<Lang>`, `lsp.<server>`. Developer-owned: not an AI asset, not manifest-eligible |
| `MiseConfig` (logical) | downstream `<project>/mise.toml` (#325) | Runtime versions and tool environment — `[tools]`, `[env]`, `[tool_alias]` (#331), optional `[settings]`. Developer-owned: no refresh mapping, not manifest-eligible, tracked by git |
| `GodotGuiOverlay` (logical) | downstream `<project>/docker-compose.godot-gui.yml` (#331) | Compose overlay for the dev service (WSLg mounts, `/dev/dxg`, env). Inert unless listed in `devcontainer.json :: dockerComposeFile`. Developer-owned: not manifest-eligible, no refresh mapping |
| `ClaudePluginSettings` (logical) | `.claude/settings.json :: extraKnownMarketplaces`, `enabledPlugins` (#325) | Declarative Claude Code plugin set read by Claude Code and by the `setup_plugins.sh` fallback. Part of the refresh-managed settings file |
| `AgentDefinition` (logical) | `scripts/lib/agents.sh :: AGENT_DEFINITIONS` (#335); byte-identical copy in `refresh-assets.sh` | One record per known agent — `id\|display\|command\|install\|reads_shared\|destinations`. Single source for validation, prompts, install flags, plugin loading, display strings and refresh gating |
| `AgentSelection` (internal) | JSON emitted by `agent_selection_resolve` (#335) | `{primary, review, installed[], ai_profile, codex_enabled, primary_display, review_display, dual}` — never persisted as-is; projected into the profile, manifest and placeholders |
| `ReviewerDefinition` (logical) | Reviewer table in `.claude/skills/review/SKILL.md` Phase 2 (#335) | One row per reviewer — id, display, flags, kind (external CLI \| native), availability check, invocation, model/effort source, artifact label, unavailable hint. Rows in table order: `codex`, `agy` (#336), `claude` |
| `AgyReviewSettings` (internal, #336) | Built per run by `.claude/scripts/review-agy.sh`; passed as `agy --settings` (session only, never saved) | `{agentMode: "", toolPermission: "request-review", allowNonWorkspaceAccess: false, artifactReviewPolicy: "always-proceed", disableSlashCommands: true, permissions: {allow, ask, deny}, modelProvider?: "gemini"}`. The user's saved rule lists are copied in, and `deny` gains `write_file(*)`, `command(*)`, `mcp(*)`, `read_url(*)`, `execute_url(*)` |
| `AgyReviewMeta` (internal, #336, extended #339) | `review-agy.sh --meta-file` | `{reviewer: "agy", auth: account\|api-key, model: <requested id>\|"<label> (configured)"\|"default", effort: <requested effort>\|"inherited", config: absent\|unreadable\|valid\|invalid\|"", model_confirmed: bool, status: SUCCESS\|<agy status>\|ERROR\|TIMEOUT\|NO_RESULT\|WORKTREE_CHANGED\|UNAVAILABLE\|CONFIG_INVALID\|MODEL_MISMATCH, conversation_id, worktree_unchanged}`. `model_confirmed` is true only for a `SUCCESS` run whose `init.model` equalled the requested id. Written atomically to a regular, non-symlink path outside the worktree and its git directories. Source of the review artifact label `Antigravity CLI (model: <model>, reasoning effort: <effort>)` |
| `AgyReviewConfig` (logical, #339) | downstream `<project>/.tarnished/review-agy.json`; source `templates/agy/.tarnished/review-agy.json` | `{"$comment"?: string, model?: string\|null, effort?: string\|null}`. Shipped value: Gemini Neon (High), as the catalog id `gemini-4-neon-high` plus effort `high`. The **only** declaration site of the `agy` external-review model and effort, and the only distributed file that may name a Gemini model id. Read and validated by `review-agy.sh` from the **reviewed worktree** and passed as `--model` / `--effort` to review runs only; interactive `agy` sessions never read it. agy-owned agent destination: refresh-managed (backup, then replace) only while the identifier keys name `agy`; manifest-excluded; tracked by git without a gitignore block (`.tarnished/` is not ignored). In this repository's workspace it is kept current by `verify-mirrors.sh` |
| `AgyMcpConfig` (logical, #336) | downstream `<project>/.agents/mcp_config.json` | `{mcpServers: {context7: {command: "npx", args: ["-y", "@upstash/context7-mcp"]}}}`. agy-owned agent destination. Refresh-managed (backup, then replace) only while the profile or manifest identifier keys name `agy`; the file's presence alone is not evidence, so a user-authored copy in a project that never selected `agy` is never touched. Manifest-excluded; tracked by the agy gitignore block. In this repository's workspace (unrendered profile) it is kept current by `verify-mirrors.sh`, not by refresh |

## Type Definitions

### `ProjectConfig` (project-wide canonical schema)

```rust
pub struct ProjectConfig {
    pub default_project: ProjectReference,                      // required
    #[serde(default)]
    pub field_defaults: HashMap<String, String>,
    #[serde(default)]
    pub schedule_defaults: Option<ScheduleDefaults>,
    #[serde(default)]
    pub pr_status: Option<PrStatusConfig>,
    #[serde(default)]
    pub label_projects: HashMap<String, LabelProjectConfig>,    // added in #230
}

pub struct LabelProjectConfig {
    pub owner: String,
    pub number: u32,
    #[serde(default)]
    pub field_defaults: HashMap<String, String>,
}
```

Backward compatibility: every additive field is `#[serde(default)]`, so old configs continue to parse.

### `BranchPrefixes` and dual-format deserialization (#228)

```rust
pub struct BranchPrefixes {
    pub major: Vec<String>,
    pub minor: Vec<String>,
    pub patch: Vec<String>,
}
```

Custom `Deserialize` accepts:

- **Format A (legacy template)**: `branches: [{prefix, bump}]` — coalesced into `BranchPrefixes` by grouping `prefix` by `bump`.
- **Format B (canonical)**: `versioning.branch_prefixes: {major: [...], minor: [...], patch: [...]}` — direct.

When neither is present, all branches default to `BumpType::Rc`.

### `IssueLabel` and `GetIssueResponse` (#230)

```rust
pub struct IssueLabel {
    pub name: String,
}

pub struct GetIssueResponse {
    pub node_id: String,
    pub number: u64,
    pub title: String,
    pub body: Option<String>,
    pub html_url: String,
    #[serde(default)]
    pub labels: Vec<IssueLabel>,
}
```

`labels` is `default` so older mocked payloads without labels still deserialize.

### `modules.json` schema (monorepo registry, #263)

JSON file at the root of a monorepo target produced by `setup.sh --monorepo`. Read and mutated by `scripts/lib/common.sh` helpers via `jq`. There is no Rust counterpart — `erd` does not consume this file today.

```json
{
  "version": 1,
  "modules": [
    { "name": "jing", "path": "jing", "language": "python", "services": [] },
    { "name": "kir",  "path": "kir",  "language": "node",   "services": [] }
  ]
}
```

| Field | Type | Required | Constraints / notes |
| --- | --- | --- | --- |
| `version` | integer | yes | Schema version; readers MUST reject unknown majors. Currently `1`. |
| `modules` | array | yes | May be empty after init if user accepted no modules; FR-2 enforces ≥1 in interactive flow. |
| `modules[].name` | string | yes | `^[a-z][a-z0-9_-]*$`, max 50 chars, unique within file. |
| `modules[].path` | string | yes | Relative path from repo root. Currently equals `name`; field is reserved for future flexibility (nested layouts). |
| `modules[].language` | string | yes | One of the `AVAILABLE_LANGUAGES` ids: `rust`, `python`, `node`, `deno`, `latex`, `go` (#274), `godot` (#331). |
| `modules[].services` | array of string | yes (may be empty) | Informational record of services declared at registration. The actual compose runs project-wide using `{{PROJECT_NAME}}-<svc>` names, shared across modules. |

**Forward compatibility (NFR-2)**: Readers ignore unknown top-level keys and unknown per-module keys. Adding fields like `commands`, `version_file`, `package` (à la elsur) is non-breaking. The `version` field is the breaking-change escape hatch — bumping to `version: 2` allows incompatible changes that older `setup.sh` versions correctly reject with a clear error.

**Idempotency**: `add_module_entry <name> ...` returns exit `2` on duplicate `name`, which the caller (interactive add-module flow) translates into the FR-9 overwrite prompt.

### `.tarnished-manifest.json` schema (downstream upgrade provenance)

Each root/module scope has `manifest_version: 2`, existing version/commit/timestamp/options metadata, and `files: {relative_path: "sha256:<64 lowercase hex>"}`. Empty maps are valid. Files are eligible copied runtime helpers under `.devcontainer/scripts/`, excluding `post.sh`, sidecars and all project-owned seeds/settings. Hashes describe last successfully installed or exactly distribution-matched bytes. Conflicts, failed writes, user deletions and unpruned removals retain old hashes. Only successful prune drops a removal entry. Equivalent writes preserve timestamps/state bytes.

Version-1 entries are untrusted. Bootstrap compares eligible staged distribution candidates without scanning the downstream repository; only exact matches establish provenance without mutation. A supplied historical ref selects comparison content, not permission to trust legacy observed hashes. Re-bootstrap preserves trusted edited/deleted entries. Missing eligible version-1 paths become optional `deleted_paths` tombstones in version 2, disjoint from `files`. These preserve deletion intent across repeated bootstrap/upgrade/refresh without granting content ownership. Restoring an exact distributed file permits explicit adoption and clears its tombstone. Validate schema, hash format, scope-relative path components and absence of symlinks before all target access.

### `.tarnished/refresh-state.json` schema

Versioned local metadata: `{schema_version: 1, entries: {destination: entry}}`. Each entry records nested `mapping: {repo, src, dst, overlay}`, `sha256` (64 lowercase hexadecimal characters without a prefix), `origin` (`upstream` or `overlay`), and diagnostic source `commit`. `overlay` is a relative path or `null`. It binds a successful installation or exact match to the complete mapping. Mapping changes preserve old destinations rather than granting deletion authority. Advance entries only after success; retain old baselines on failed installation or mapping conflicts. Currently distributed deleted files are restored; differing existing bytes are backed up before replacement. Overlay-origin content is never automatically pruned. Malformed or symlink state cannot authorize updates. State is excluded from distribution and manifests.

Example with a syntactically valid illustrative digest (actual entries contain the installed content hash):

```json
{
  "schema_version": 1,
  "entries": {
    ".agents/skills/flow/SKILL.md": {
      "mapping": {
        "repo": "https://github.com/TE-ToshiakiTanaka2/tarnished.git",
        "src": "templates/codex/.agents/skills",
        "dst": ".agents/skills",
        "overlay": ".agents/skills.local"
      },
      "sha256": "0000000000000000000000000000000000000000000000000000000000000000",
      "origin": "upstream",
      "commit": "example-source-commit"
    }
  }
}
```

### AI replacement backups

`.tarnished/backups/<unique-run>/<original-relative-path>` stores verified exact pre-replacement bytes in a private directory. Allocate lazily, never overwrite earlier run backups, never enroll this reserved tree in refresh or manifest ownership, and never prune it automatically. No state schema change is needed: state continues to describe successfully installed effective bytes.

## Relationships

```mermaid
erDiagram
    ProjectConfig ||--|| ProjectReference : "default_project"
    ProjectConfig ||--o{ LabelProjectConfig : "label_projects (key=label name)"
    ProjectConfig ||--o| ScheduleDefaults : "schedule_defaults"
    ProjectConfig ||--o| PrStatusConfig : "pr_status"
    GetIssueResponse ||--o{ IssueLabel : "labels"
    LabelProjectConfig {
        string owner
        u32 number
        map field_defaults
    }
    ProjectReference {
        string owner
        u32 number
    }
    ModulesRegistry ||--o{ ModuleEntry : "modules"
    ModulesRegistry {
        int version
    }
    ModuleEntry {
        string name
        string path
        string language
        array services
    }
    Manifest ||--o{ ManifestFileEntry : "files (path -> hash)"
    Manifest ||--|| ScaffoldOptions : "scaffold_options"
    Manifest {
        int manifest_version
        string tarnished_version
        string tarnished_commit
        string created_at
    }
    ScaffoldOptions {
        array languages
        array services
        bool github_actions_enabled
        bool auto_tag_enabled
        string ai_profile
        bool codex_enabled
        string primary_agent_id
        string review_agent_id
        array installed_agents
        bool zed_enabled
        bool monorepo
    }
    AgentDefinition ||--o{ ScaffoldOptions : "ids validate installed_agents"
    AgentDefinition {
        string id
        string display
        string command
        string install
        bool reads_shared
        array destinations
    }
    ReviewerDefinition }o--|| AgentDefinition : "id must be a known agent"
    ReviewerDefinition {
        string id
        string flags
        string kind
        string availability
        string invocation
        string model_effort_source
        string artifact_label
    }
    ManifestFileEntry {
        string path
        string sha256
    }
    MiseConfig ||--o{ MiseToolEntry : "[tools]"
    MiseConfig ||--o{ MiseEnvEntry : "[env]"
    MiseConfig ||--o{ MiseToolAlias : "[tool_alias]"
    MiseToolAlias |o--|| MiseToolEntry : "backs (same name)"
    MiseToolAlias {
        string name
        string backend_spec
    }
    MiseToolEntry {
        string tool
        string version_or_table
    }
    MiseEnvEntry {
        string name
        string value_or_table
    }
    ClaudePluginSettings ||--o{ EnabledPlugin : "enabledPlugins"
    ClaudePluginSettings ||--o{ KnownMarketplace : "extraKnownMarketplaces"
    EnabledPlugin }o--|| KnownMarketplace : "id suffix @marketplace"
    EnabledPlugin {
        string id
        bool enabled
    }
    KnownMarketplace {
        string name
        string source_type
        string repo_or_url
    }
```

## Schemas / Migrations

This project is a single-binary CLI with no persistent database. The "schemas" are YAML config files, the JSON modules registry (#263), and a few generated text artifacts. Their evolution:

| File | Migration | Issue |
| --- | --- | --- |
| `versioning.yml` | Dual-format deserializer added; both Format A and Format B accepted, Format B canonical going forward | #228 |
| `.github/project.yml` | `label_projects` map added (optional) | #230 |
| `setup.sh` completion message | Expanded to 5 commands + workflow line | #246 |
| `setup_plugins.sh` (templates/claude/.devcontainer/scripts/) | `setup_mcp.sh` renamed; `claude mcp add` → `claude plugins install`; per-plugin failure isolation; marketplace registration helper added | #249, #255 |
| `setup_plugins.sh` (workspace + template) | `is_claude_authenticated` pre-flight gate added (`[[ -s "$HOME/.claude/.credentials.json" ]]`); skips with guidance when unauthenticated so first-run `post.sh` no longer aborts. Template variant also adopts `ensure_claude_marketplace` + `try_install_plugin` from the workspace variant; the two files are now structurally aligned. | #273 |
| `_shared/{branch,issue}/SKILL.md` | Common branch & issue creation logic extracted | #242 |
| `_shared/design-migration/SKILL.md` | One-shot migration of `docs/design/#{issue}/` → `docs/design/shared/*` | #257 |
| `docs/design/shared/*` | New layer for cumulative project truth | #257 |
| `.claude/commands/erd/*.md` | Internalized SuperClaude front-half skills as `/erd:*` slash commands | #240 |
| `.gitignore` (downstream-project seed) | Per-file blacklist (`.claude/settings.local.json`, `.codex/config.local.toml`) replaced with marker-guarded whitelist blocks for `.claude/*` and `.codex/*`; always-ignore added for `.serena/` and `screenshots/` | #259 |
| `.agents/skills/*` (Codex projects) | Repo-local Codex skills for `issue`, `design`, `implement`, `review`, `pr`, and (from #308) `flow`; copied by `templates/codex/plugin.sh` and allow-listed by the Codex skills gitignore block (generalized to shared `.agents` assets by #335) | Codex workflow parity / #308 |
| `.codex/config.toml` (workspace + template) | Workspace gains the file (new); template bumps `model` from `gpt-5.3-codex` → `gpt-5.4` and adds `model_reasoning_effort = "high"`. Workspace and template kept in sync. | #261 |
| `.codex/config.toml` (workspace + template) | `model` bumped `gpt-5.4` → `gpt-5.5`. Repairs the invalid `"gpt-5.5/"` value accidentally committed to the workspace copy in #288 and restores workspace/template parity. | #292 |
| `.codex/config.toml` (workspace + template) | `model` pinned to `gpt-5.6-sol` and `model_reasoning_effort` raised to `ultra`. `/review` now reads both back and records them in the review artifact header, so a config change is attributable rather than silent. | #308 |
| `.claude/skills/flow/`, `.tarnished/workflows/flow.md`, `.agents/skills/flow/` | New lifecycle orchestration entrypoint across all three altitudes. `workflows/flow.md` joins the central refresh distribution; old installations may still lack it, so the SKILL tolerates its absence. | #308 |
| `.claude/skills/_shared/delegation/SKILL.md` | Role vocabulary, stage/role matrix, model binding, and the subagent escalation protocol. Refresh-managed, so it arrives downstream on the next container start. #312 replaces the role vocabulary and the routing principle. | #308 / #312 |
| `.claude/agents/designer.md`, `.claude/agents/executor.md` | Writing subagents for the `design` and `implement` stages, each carrying a pinned model and the blocked-result protocol. Refresh-managed. `advisor.md` is removed in the same change. | #312 |
| `docs/design/#{issue}/orchestrator-review.md` | Audit trail of the orchestrator's review of the designer's artifacts — findings, rounds used, and what was revised. Committed with the design artifacts. Deliberately **not** an evidence key: because the commit follows the review, the design commit itself records that the review happened. | #312 |
| `.gitignore` (workspace) | Codex whitelist block (`# Codex CLI (track shared config only)` + `.codex/*` + `!.codex/config.toml`) and Codex agent skills block (`.agents/*` + `!.agents/skills/` + `!.agents/skills/**`) appended to the workspace's own `.gitignore` so local agent/auth files are never committed | #261 / Codex workflow parity |
| `.claude/settings.json` (workspace) | `permissions.allow` gains `Bash(codex:*)` so `/review` can invoke the Codex CLI without per-call approval | #261 |
| `modules.json` (downstream monorepo target) | New schema introduced for monorepo support; `version: 1` with a `modules: []` array. Forward-compatible via unknown-key tolerance and a `version` escape hatch. | #263 |
| `modules.json :: modules[].language` accepted values | Widened from `{rust, python, node, deno, latex}` to add `go`. Schema `version` unchanged (additive widening is non-breaking per NFR-2: tolerant readers ignore unknown values). | #274 |
| Language plugin contract (`templates/languages/<lang>/plugin.sh`) | `plugin_post_copy` split into `plugin_post_copy_shared(target_dir)` + `plugin_post_copy_module(target_dir, module_name)`. Existing `plugin_post_copy` retained as a backward-compat shim. | #263 |
| `templates/languages/go/` (downstream Go scaffold) | New plugin following the Rust shape: gofmt + golangci-lint + gotestsum, per-module `.golangci.yml`, marker-guarded `post.sh` block keyed on `GO_POSTSH_MARKER`. `go mod init` and `src/` scaffolding intentionally omitted (user retains control). | #274 |
| `Dockerfile.dev` and `.devcontainer/scripts/post.sh` language toolchain blocks | Now wrapped in marker comments (`# >>> <lang> toolchain >>>` … `<<< <lang> toolchain <<<`) and gated by `grep -q` checks for block-level idempotency, so `setup.sh --add-module` re-runs are no-ops for shared assets. Since #325 the only language `Dockerfile.dev` block left is latex's (python's ENV block moved to `mise.toml [env]`). | #263, #325 |
| `.tarnished-manifest.json` (downstream target) | New schema introduced for upgrade tracking; `manifest_version: 1`. Lives at the scope root (one root manifest in single-mode, root + per-module in monorepo). Forward-compatible via unknown-key tolerance and a `manifest_version` escape hatch. | #265 |
| `copy_with_confirm` / `copy_dir_with_confirm` (`scripts/lib/common.sh`) | Extended to opportunistically record `(<rel_path>, sha256)` into a global `MANIFEST_TRACKED` map when `MANIFEST_RECORDING=true`. Default off — pre-#265 callers see byte-equivalent behavior (NFR-1). | #265 |
| `templates/core/plugin.sh` and `templates/languages/<lang>/plugin.sh` | Direct `cp` calls migrated to `copy_with_confirm` so manifest recording captures every verbatim file. The plugin contract itself is unchanged. | #265 |
| `.github/workflows/*.yml` JS-action pins (root) | Migrated to Node-24-native majors: `actions/checkout@v5`, `actions/cache@v5`, `actions/github-script@v8`, `actions/upload-artifact@v6`, `softprops/action-gh-release@v3`. Composite actions (`dtolnay/rust-toolchain@stable`, `taiki-e/install-action`) unchanged. Selection rule: earliest major with `action.yml` `runs.using: node24` as default. Driven by GitHub's 2026-06-02 forced cutover and 2026-09-16 removal of Node 20 from runners. Templates under `templates/github-actions/*` and `templates/languages/*/.github/workflows/` are out of scope here and will be migrated in a follow-up issue. | #267 |
| `templates/agent-workflows/.tarnished/refresh.json` (downstream + workspace) | New file introduced for always-latest asset sync; `schema_version: 1`. Distributed verbatim with the rest of `.tarnished/` by `templates/agent-workflows/plugin.sh`. Forward-compatible via unknown-key tolerance and a `schema_version` escape hatch. | #279 |
| `templates/claude/.claude/rules/shell.md` | New file in the Claude template — moved from `/workspace/.claude/rules/shell.md` so the language-agnostic shell rules are distributed to every Claude-enabled scaffold (and refreshed always-latest by `refresh-assets.sh`). The workspace copy is kept in sync as dogfooding (#261-style). | #279 |
| `templates/core/.devcontainer/scripts/refresh-assets.sh` (downstream + workspace) | New script that performs the always-latest sync. Wired into `post.sh` by `templates/core/plugin.sh::plugin_post_copy` (marker-guarded block `# Tarnished Asset Refresh`) and into `templates/core/.devcontainer/devcontainer.json` as `postStartCommand`. Always returns `0` (FR-5). | #279 |
| `MANIFEST_EXCLUDE_GLOBS` (`scripts/lib/common.sh:126`) | Extended with always-latest `.claude/{commands,skills,scripts}` directories, file-managed `.claude/rules/shell.md`, and their `.local` overlay sidecars. Excludes always-latest paths from manifest tracking — keeps `--create-manifest` from hashing them and keeps `--upgrade` from applying lifecycle decisions to them. Pre-#279 manifests that already contain hashes for these paths become inert; the next `--create-manifest` produces a clean manifest. | #279, #281 |
| `MANIFEST_EXCLUDE_GLOBS` (`scripts/lib/common.sh:126`) | Further extended with directory-managed `.github{,/*}` so CI workflow / GitHub-side configuration files (`.github/project.yml`, `.github/versioning.yml`, `.github/workflows/*.yml` including the per-language `*-quality-check.yml`) are user-owned: scaffold still emits them, but `--upgrade` never records, decides, or prunes them. `apply_decisions_for_scope` (`setup.sh`) gains a defensive filter on `OLD_HASHES` that drops excluded paths before the lifecycle loop, so pre-#286 manifests still listing `.github/*` are migrated silently on the first post-#286 `--upgrade` (the new manifest written at end-of-scope no longer lists them). | #286 |
| `.claude/settings.json` + `.claude/scripts/deny-check.sh` (workspace + `templates/claude` + `templates/languages/*`) | Hook/permission repair: `deny-check.sh` reads the Bash command from the hook's stdin JSON (`.tool_input.command`) instead of the nonexistent `CLAUDE_BASH_COMMAND` env var; language-template PostToolUse hooks move file patterns from `matcher` (tool-name-only per Claude Code docs) to per-handler `if` rules and read the file path from stdin JSON (quoted) instead of the nonexistent `$CLAUDE_FILE_PATH`; deny rules normalized to canonical `Bash(prefix:*)` form and aligned with the script's regex list (`git config` deny narrowed to `--global`, `apt-get` / `sudo rm -rf` added); PreToolUse hook path is `$CLAUDE_PROJECT_DIR`-relative; node hook invokes `pnpm exec biome`. Prior to this fix none of the PostToolUse hooks or deny-check patterns had ever fired. | #299 |
| `<project>/.zed/settings.json` (downstream, optional) | New file introduced by `setup.sh --zed`: Zed project settings assembled from `templates/core/.zed/settings.json` (installed by `copy_with_confirm` — first contributor) plus each selected language's `templates/languages/<lang>/.zed/settings.json` fragment (merged by `merge_zed_settings`). Absent without `--zed`. Developer-owned: no `refresh.json` mapping, no manifest entry (outside `_manifest_path_eligible`), tracked by git (no `update_gitignore` block). | #323 |
| `<project>/.devcontainer/devcontainer.json :: customizations` | Gains an optional sibling `zed` next to the always-present `vscode`. `merge_devcontainer_json` now carries `customizations.zed` through the merge (`extensions` as a `unique` union, other keys object-merged) and emits the key **only** when the base or the overlay declares one, so output without `--zed` is byte-identical to pre-#323. Other `customizations.*` namespaces (e.g. `codespaces`) are still dropped by the rebuild. | #323 |
| `scaffold_options.zed_enabled` (manifest) | New optional boolean, absent in every pre-#323 manifest and read as `// false`. Inferred by `infer_scaffold_options` from the existence of `<scope>/.zed/settings.json`, not from the CLI flag, so removing the file correctly flips the record at the next `--create-manifest`. `manifest_options_valid` validates its type when present; no migration is required. | #323 |
| `.devcontainer/devcontainer.json` (downstream + workspace) | `features` removed from every flavor (core: git, github-cli, claude-code; codex/node: node; python: python + uv; rust; go; deno; postgresql/mysql clients). The codex overlay file is deleted. `merge_devcontainer_json` no longer special-cases `features`: it is emitted only when the base or overlay has one, so a developer's own features survive add-module. Workspace `devcontainer-lock.json` deleted. | #325 |
| `<project>/mise.toml` (downstream + workspace) | New developer-owned file — see "mise.toml schema". Not manifest-tracked, not refreshed. | #325 |
| `docker/Dockerfile.dev` (core template + workspace) | Rewritten: root apt (adds git, build-essential, curl, gnupg, minisign), `gh` from the signed apt repo, pinned + verified mise, one `SHELL` anchor for plugin OS blocks, then `USER vscode` + shims on `PATH` + `MISE_TRUSTED_CONFIG_PATHS` + `mise install` inside `# >>> mise runtimes >>>`. `ln -sf /bin/bash /bin/sh` removed. Workspace copy byte-identical. postgresql/mysql gain `# >>> <svc> os-packages >>>` apt blocks. | #325 |
| `.devcontainer/scripts/post.sh` (core template + workspace) | `setup_sudo_path` and the trailing "Claude Code Setup" probe removed; new marker blocks `# mise Runtime Setup` and `# Claude Code Setup`; required order mise → Claude Code → Codex → plugins. Existing downstream `post.sh` files are not migrated automatically. | #325 |
| `.devcontainer/scripts/{setup_mise,setup_claude,npm_global_cli}.sh` | New manifest-eligible helpers shipped by core (delivered as `NEW` by `--upgrade`); `setup_codex.sh` rewritten on the shared npm helper; `setup_plugins.sh` reads `enabledPlugins` instead of a hard-coded context7/serena/playwright list. | #325 |
| `.claude/settings.json` (claude template + workspace) | Gains `extraKnownMarketplaces` + `enabledPlugins` (`context7` only). Arrives downstream through the next refresh. | #325 |
| `templates/languages/godot/` (downstream Godot scaffold) | New tooling-only flavor. It writes `mise.toml` entries (`godot` .NET editor through an aliased `github:` backend, `dotnet` 10 LTS, `uv`, gdtoolkit through an aliased `pypi:` backend with a private CPython, two `DOTNET_*` env entries), a `godot` OS-package block, a `# Godot Engine Setup` `post.sh` block, the root gitignore block `# Godot (engine caches and export output)`, per-module `gdlintrc` / `.editorconfig`, `godot-quality-check.yml`, and the opt-in `docker-compose.godot-gui.yml`. `modules.json` languages widen to include `godot` (additive, schema `version` unchanged). `mise_toml_ensure` accepts the `tool_alias` section, `mise_toml_has_key` is new, and `replace_placeholders` lists the overlay. Output of the other flavors is byte-identical. | #331 |
| `templates/languages/latex/.claude/rules/latex.md` (downstream LaTeX scaffold) | New rules file — LaTeX gains `rules/latex.md` for parity with the other five languages; `latex/plugin.sh::plugin_post_copy_shared` copies the rules dir like the rust/node plugins. Also: `setup.sh::load_selected_plugins` warns when `node` and `deno` are both selected (their `*.ts`/`*.tsx` format hooks compete), and all `templates/**/plugin.sh` file modes normalized to 644 (they are sourced, never executed). | #301 |
| `.tarnished/agent-profile.json` (template + workspace mirror) + `scaffold_options` | Additive identifier keys `primary_agent_id`, `review_agent_id` (id or `"none"`), `installed_agents` (array). Legacy keys kept; `ai_profile` remains a legacy projection and is never extended. Absent keys ⇒ pre-#335 interpretation; no migration. `manifest_options_valid` accepts both shapes. Module-scope manifests carry no identifier keys | #335 |
| `.agents/skills/*` + `AGENTS.md` (shared, source `templates/codex/`) | Reworded vendor-neutral; `flow/references/execution.md` split into a shared file and `execution-codex.md` (Codex tool translation, `$skill` invocation and the bypass-flag note moved out of `AGENTS.md`). `openai.yaml` unchanged (Codex-only). Source path unchanged so refresh state and explicit mappings stay valid; installed by capability-gated `common.sh` helpers | #335 |
| `scripts/lib/refresh-legacy.json :: helper_hashes` | Gains the shipped pre-#335 `refresh-assets.sh` (`0860b09…`, `sha256:dfdee22f…`) so `setup.sh --refresh` migrates it without a trusted manifest entry | #335 |
| Agent definition + profile/manifest ids | New row `agy\|Antigravity CLI\|agy\|optional\|true\|.agents/mcp_config.json`; `agy` becomes a valid value of `primary_agent_id`, `review_agent_id` and `installed_agents`. Additive: older checkouts reject a manifest naming `agy` as invalid scaffold options (they do not know the agent), and older updaters ignore the unknown id | #336 |
| `templates/agy/` (downstream Antigravity CLI scaffold) | New optional agent flavor. It writes `.agents/mcp_config.json`, `.devcontainer/scripts/setup_agy.sh`, the `# Antigravity CLI Setup` `post.sh` block, `devcontainer.json :: remoteEnv.PATH` (+ `/home/vscode/.local/bin`) and the gitignore block `# Antigravity CLI (track workspace MCP config)`. The shared `.agents/skills` gains `flow/references/execution-agy.md`; `.claude/scripts/` gains `review-agy.sh` (every project). Output without `--agy` is unchanged except for those two shared files | #336 |
| `MANIFEST_EXCLUDE_GLOBS`; `refresh-legacy.json :: helper_hashes` | Gains `.agents/mcp_config.json`; gains the shipped #335 `refresh-assets.sh` (`091017e…`, `sha256:283e4053…`) | #336 |
| `.codex/config.toml` (workspace + template) | `model` bumped `gpt-6-astra` → `gpt-6.3-astra`; `model_reasoning_effort` stays `high`. The shared key changes the Codex session default and the review model together. Arrives downstream on the next refresh (backup, then replace) | #339 |
| `<project>/.tarnished/review-agy.json` (agy projects) + agent definition | New agy-owned file declaring the `agy` external-review model and effort (`AgyReviewConfig`). The `agy` row's destinations become `.agents/mcp_config.json,.tarnished/review-agy.json`, a code-derived row, gated, and not a default `refresh.json` row. `MANIFEST_EXCLUDE_GLOBS` gains the path. `refresh-legacy.json :: helper_hashes` gains the shipped #336 `refresh-assets.sh` (`2942806…`, `sha256:2b1d7f10…`). Existing agy projects receive it through `--refresh` / root `--upgrade`; until then, and in any branch without it, reviews use `agy`'s own settings as before | #339 |
| `AgyReviewMeta` | Additive fields `config`, `model_confirmed`; statuses `CONFIG_INVALID`, `MODEL_MISMATCH` | #339 |
| `.claude/settings.json` + `.claude/agents/{designer,executor}.md` (claude template + workspace) | Role re-pin with reasoning effort: settings `model` re-pinned to `claude-fable-5-2` (Fable 5.2) and new top-level `effortLevel: "high"`; designer frontmatter gains `effort: high` (model unchanged); executor `model` moves from Sonnet 5.5 to `claude-opus-5-5` and gains `effort: medium`. `merge_claude_settings` already carries `effortLevel` (regression-tested). Arrives downstream through the next refresh. | #333 |
| `.claude/agents/{designer,executor}.md` + `.claude/skills/_shared/delegation/SKILL.md` (claude template + workspace) | Delegated-role re-pin, values only: designer `model` moves from Opus 5.5 to `claude-opus-5-6[1m]` (suffix kept, `effort: high` unchanged); executor `model` moves from Opus 5.5 to `claude-sonnet-5-6` (bare ID) and `effort` rises from `medium` to `high`. The delegation table restates both. Orchestrator settings, `code-reviewer`, the profile and the reviewer configurations are unchanged. Arrives downstream through the next refresh; a project whose account cannot use a pin overrides it with `roles.<role>.model`. | #341 |

No SQL, no database migrations — config files (including `mise.toml`, #325), the JSON modules registry, and the seeded `.gitignore` are the only schemas.

### `.tarnished/refresh.json` schema (AI distribution)

Project-owned schema 1 retains `upstream: {repo_url, branch}`, `clone_dir`, and `managed_paths: [{src, dst, overlay}]`. Paths are relative to the upstream/project roots, contain no traversal or symlink components, and destination mappings do not overlap. Empty explicit mappings are a valid no-op. Optional `use_default_managed_paths` defaults false; shipped defaults set true. True reads the validated default `managed_paths` catalog from the current upstream cache, falling back with a warning to the project snapshot. It never replaces project upstream/cache/profile choices. A custom whitelist remains authoritative unless the developer explicitly opts into defaults.

The default catalog covers Claude commands/skills/scripts/agents and shared shell rules, the shared `.agents/skills` (source `templates/codex/.agents/skills`, unchanged by #335; applied when an enabled agent reads shared assets), shared `.tarnished/workflows/*.md` file mappings, the separate `.tarnished/workflows/erd` projection, and complete `.claude/settings.json` / applicable `.codex/config.toml` files (applied while Codex is enabled — agent-owned destinations come from the agent definition, #335). With defaults enabled, the current updater augments the selected catalog, in code, with `.claude/settings.json` and one row per agent destination (`templates/<id>/<dst> → <dst>`, derived from its definition block; #336). Codex's derived row equals its catalog row. Antigravity CLI's rows `templates/agy/.agents/mcp_config.json → .agents/mcp_config.json` and `templates/agy/.tarnished/review-agy.json → .tarnished/review-agy.json` (#339) are deliberately **not** rows of the default `refresh.json`, because already-deployed updaters read the upstream catalog without an `agy` gate. Explicit custom/empty mappings remain authoritative and receive no derived rows. Corresponding configured `.local` sidecars provide whole-file overrides; native local settings are preserved and are not replacement overlays. Profiles remain project-owned. Every destination/sidecar is excluded from manifests; directory exclusions include both the root and `root/*` forms. The entire `.tarnished/backups/` subtree is reserved against refresh and manifest/prune ownership.

Refresh enumerates source and overlay regular files plus prior state and installs currently distributed AI targets even when their live content is unknown, edited or previously deleted. Differing existing bytes require a verified backup in a unique private `.tarnished/backups/refresh.XXXXXX/` run, retaining original relative paths, before replacement; this includes custom keys in distributed settings files. Backups are reported and never automatically deleted. Matching bytes can establish a baseline without mutation. Failed backups or detected concurrent changes preserve the live file and prior baseline. Project-only siblings and configured sidecars are preserved. Removal requires a trusted upstream-origin baseline, unchanged current bytes and proven upstream disappearance; unknown/edited obsolete files and overlay-origin content are preserved. Same-SHA invocations still reconcile local state/config/overlays. Dry-run never writes target files, configuration, state, backups or persistent cache. Runtime errors warn and exit 0 except unknown CLI flags.

Existing refresh configuration is never refresh-overwritten. Current setup can create missing config or migrate an exactly recognized old default mapping list with no explicit opt-in value while preserving other fields. Explicit custom/empty lists and false opt-in values remain authoritative. Legacy differing active AI targets use verified backup-before-replacement without one-time conflict adoption. Current setup supplies the trusted updater even when candidate bytes come from an older selected ref; recognized installed legacy updaters can migrate safely, while edited/unrecognized helpers require explicit review and migration before container start.

### `.zed/settings.json` schema (Zed project settings, #323)

Present only in projects scaffolded with `setup.sh --zed`. Strict JSON as
generated; Zed itself also accepts JSONC, and `merge_zed_settings` tolerates
comments on input (they are not preserved). Every key is optional from Zed's
perspective; Tarnished writes only the ones below.

| Key | Type | Written by | Purpose |
| --- | --- | --- | --- |
| `terminal.shell.program` | string (`"bash"`) | `templates/core` | Integrated terminal shell inside the container |
| `file_scan_exclusions` | array of glob strings, with the sentinel `"..."` preserving Zed's defaults | `core` + every language | Keep build/cache directories out of the file tree, finder and search |
| `languages.<Lang>.formatter` | `"language_server"`, `{"language_server": {"name": "<lsp>"}}` or `{"external": {"command": …, "arguments": […]}}` | python (`ruff`), node (`biome`), deno/go (`language_server`), godot (`GDScript` → external `gdformat -`, #331) | Format-on-save tool per language |
| `languages.<Lang>.format_on_save` | `"on"` / `"off"` | python, node, deno, go, godot | Enables the format pipeline |
| `languages.<Lang>.code_actions_on_format` | object of action → bool | python (`source.organizeImports.ruff`), node (`source.fixAll.biome`, `source.organizeImports.biome`) | Phase 1 of Zed's two-phase format pipeline |
| `languages.<Lang>.language_servers` | array of names, `!name` to disable | deno | Replaces the built-in TS servers with `deno` |
| `lsp.<server>.initialization_options` | object passed to the LSP | rust (`rust-analyzer.check.command = "clippy"`), go (`gopls.staticcheck = true`) | Per-language diagnostics behavior |
| `lsp.<server>.settings` | object | deno (`deno.enable`), latex (`texlab.build.onSave = false`) | Per-language-server settings |

**Ownership**: developer-owned. The file has no `.tarnished/refresh.json`
mapping (it is not an AI asset), and it falls outside
`_manifest_path_eligible`, which admits only `.devcontainer/scripts/*.sh`
other than `post.sh`. Consequently `--create-manifest` does not hash it,
`--upgrade` never decides on it, `--upgrade --prune` cannot delete it, and no
`MANIFEST_EXCLUDE_GLOBS` entry is required. It is tracked by git —
`update_gitignore` has no `.zed/` block, which is intended for a shared
project setting.

**Composition**: the first contributing flavor installs its fragment by
`copy_with_confirm` (in practice `core`, which always runs first); every later
flavor merges through `merge_zed_settings` — objects key-wise, arrays as
`unique` unions, scalars overlay-wins. Repeated merges are byte-stable, which
is what makes an `--add-module` or staged `--upgrade` re-run a no-op.

**Forward compatibility**: unknown keys are ignored by Zed, and
`merge_zed_settings` preserves any key present only in the developer's file,
so hand-added settings survive re-runs.

### `mise.toml` schema (runtime versions, #325)

Project-root TOML read by mise (and, in parallel, any `.tool-versions` a
developer adds). Generated from `templates/core/mise.toml` plus language
plugin entries; every key is developer-owned after scaffold.

| Section | Key | Value written by Tarnished | Writer |
| --- | --- | --- | --- |
| `[tools]` | `node` | `"22"` | core (node plugin re-requests it; no-op) |
| `[tools]` | `python` | `"3.12"` | python |
| `[tools]` | `uv` | exact current release at implementation | python |
| `[tools]` | `pnpm` | exact current release at implementation | node |
| `[tools]` | `rust` | `{ version = "stable", components = ["rustfmt", "clippy"] }` | rust |
| `[tools]` | `go` | exact current release at implementation | go |
| `[tools]` | `deno` | exact current release at implementation | deno |
| `[env]` | `UV_PYTHON` | `{ value = "{{ tools.python.path }}", tools = true }` | python |
| `[env]` | `PYTHONDONTWRITEBYTECODE`, `PYTHONUNBUFFERED`, `UV_COMPILE_BYTECODE` | `"1"` | python |
| `[env]` | `UV_LINK_MODE` | `"copy"` | python |
| `[tool_alias]` | `godot` | `"github:godotengine/godot"` (only when `tools.godot` was absent) | godot |
| `[tools]` | `godot` | `{ version = "<4.x.y>-stable", asset_pattern = 'Godot_v{{ version }}_mono_linux_{{ arch(x64="x86_64", arm64="arm64") }}.zip', rename_exe = { "Godot_v*_mono_linux.*" = "godot" } }`, exact current 4.x stable at implementation (4.7.2 at design) | godot |
| `[tools]` | `dotnet` | exact current .NET 10 (LTS) SDK at implementation (`10.0.403` at design) | godot |
| `[tools]` | `uv` | same literal as python's | godot (no-op when python wrote it) |
| `[tool_alias]` | `gdtoolkit` | `"pypi:gdtoolkit"` (only when `tools.gdtoolkit` was absent) | godot |
| `[tools]` | `gdtoolkit` | `{ version = "<current>", python = "3.12" }` (`4.5.0` at design) | godot |
| `[env]` | `DOTNET_CLI_TELEMETRY_OPTOUT`, `DOTNET_NOLOGO` | `"1"` | godot |

**Write rule** (`common.sh::mise_toml_ensure`): an entry is inserted only when
its key is absent from the section in every spelling (bare or quoted key,
`[section.key]` table, top-level `section.key`). Existing entries are never
rewritten, so a developer-changed version survives every scaffold re-run,
monorepo init and `--add-module`. A monorepo root holds the union of its
modules' entries. Accepted sections: `tools`, `env`, `settings`, `tool_alias`
(#331). Keys are bare (`^[A-Za-z0-9_][A-Za-z0-9_.-]*$`): a tool whose backend
id contains `:` or `/` gets a bare name through `[tool_alias]`. **Alias
rule** (#331): a plugin writes `[tool_alias] <k>` only if
`mise_toml_has_key <file> tools <k>` reported the tool absent, and writes it
before the tool entry. A developer's existing `[tools] <k>`, which might use
another backend, is therefore never retargeted. A developer's existing alias
without a tool entry is kept, and only the tool entry is added.

**Consumers**: `docker/Dockerfile.dev` copies the file and runs `mise install`
as `vscode`; `post.sh` re-runs `mise install` (`setup_mise`) so later edits
converge without a rebuild. The `[env]` templates require trust, provided by
`MISE_TRUSTED_CONFIG_PATHS=/workspace` and by `mise install`'s automatic trust
of its active config. `{{ tools.python.path }}` is mise template syntax, not a
Tarnished placeholder: `mise.toml` must never be added to
`replace_placeholders`' file list.

**Ownership**: no `.tarnished/refresh.json` mapping, outside
`_manifest_path_eligible` (so no `MANIFEST_EXCLUDE_GLOBS` entry), tracked by
git.

### `docker-compose.godot-gui.yml` (WSLg GUI overlay, #331)

A project-root Compose file written by the godot flavor's `plugin_copy`.
Its only service key is the dev service `{{PROJECT_NAME}}`, rendered by
`replace_placeholders`.

| Key (under the dev service) | Value |
| --- | --- |
| `volumes` | `${WSLG_X11_DIR:-/tmp/.X11-unix}:/tmp/.X11-unix`, `${WSLG_DIR:-/mnt/wslg}:/mnt/wslg`, `${WSL_LIB_DIR:-/usr/lib/wsl}:/usr/lib/wsl:ro` |
| `devices` | `/dev/dxg:/dev/dxg` |
| `environment` | `DISPLAY=${DISPLAY:-:0}`, `WAYLAND_DISPLAY=wayland-0`, `XDG_RUNTIME_DIR=/mnt/wslg/runtime-dir`, `PULSE_SERVER=unix:/mnt/wslg/PulseServer`, `LD_LIBRARY_PATH=/usr/lib/wsl/lib` |

**Activation**: the file is active exactly while
`.devcontainer/devcontainer.json :: dockerComposeFile` lists
`"../docker-compose.godot-gui.yml"` after `"../docker-compose.yml"`. The
godot plugin appends the entry only on opt-in, and never sorts the list. It
is never merged into `docker-compose.yml`.

**Ownership**: developer-owned. It is outside `_manifest_path_eligible`, so
there is no `MANIFEST_EXCLUDE_GLOBS` entry, no refresh mapping, and it is
tracked by git.

### `.claude/settings.json` plugin keys (#325)

| Key | Shape | Shipped value |
| --- | --- | --- |
| `extraKnownMarketplaces` | `{ "<marketplace>": { "source": { "source": "github", "repo": "<owner>/<repo>" } } }` (also `git` + `url`) | `claude-plugins-official` → `anthropics/claude-plugins-official` |
| `enabledPlugins` | `{ "<plugin>@<marketplace>": bool }` | `{ "context7@claude-plugins-official": true }` |

Claude Code applies the marketplace after the folder-trust dialog, but does not
download an enabled external plugin by itself; `setup_plugins.sh` installs
every `true` id not reported by `claude plugin list --json`. Scaffold merges
(`merge_claude_settings`, `merge_claude_settings_hooks`) preserve both keys;
the root AI refresh replaces the whole file with the distributed copy, so a
per-developer opt-out belongs in `.claude/settings.local.json`.

### `.codex/config.toml` schema (project-level Codex CLI config, #261)

Flat top-level TOML. All keys optional from Codex's perspective; tarnished sets all four to lock in deterministic behavior across machines.

| Key | Type | Value (workspace + template) | Purpose |
| --- | --- | --- | --- |
| `model` | string | `"gpt-6.3-astra"` | Default Codex session and review model |
| `model_reasoning_effort` | string | `"high"` | Default effort for Codex sessions, including reviews |
| `approval_policy` | string | `"on-request"` | Codex prompts before destructive actions |
| `sandbox_mode` | string | `"workspace-write"` | File writes restricted to workspace |

`model` and `model_reasoning_effort` are read back by `/review` at review time and recorded in the artifact metadata header (#308, task 2-5), so a config change is visible in the artifact instead of silently changing review quality. Unset or unreadable keys are recorded as `default`. This file is the only declaration site of the Codex model (NFR-1 of #339); a change is validated with `codex exec --strict-config` plus a minimal runtime check.

### `.tarnished/review-agy.json` schema (Antigravity CLI review model, #339)

Strict JSON, one object, at most 4096 bytes, a regular non-symlink file whose parent `.tarnished` is not a symlink. Shipped by `templates/agy/` (template and workspace mirror, byte-identical).

| Key | Type | Value (shipped) | Rule |
| --- | --- | --- | --- |
| `$comment` | string | guidance text | Ignored |
| `model` | string \| null | `"gemini-4-neon-high"` (Gemini Neon (High), as listed by `agy models`) | `\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z`; null or absent = unset |
| `effort` | string \| null | `"high"` | `none` \| `low` \| `medium` \| `high` \| `xhigh` \| `max`; null or absent = unset |

No other key is allowed. When `effort` is set and the last `-` segment of `model` is an effort value, the two must be equal; for example, `…-low` with `high` is invalid. The catalog id is used rather than a base id because `agy models` lists only effort-specific ids, and `init.model` confirms the exact catalog entry (#339 research A1–A8).

`review-agy.sh` reads the file from the reviewed worktree, so a branch that changes it is reviewed with, and attributed to, the new value:

- **Absent or unreadable** (with a warning): nothing is passed. The model is recorded as `<saved label> (configured)` or `default`, and the effort as `inherited` (the pre-#339 behaviour).
- **Invalid**: exit 4 (`CONFIG_INVALID`), and `agy` is not started.
- **Valid**: `--model` / `--effort` are passed for set values. A requested model must come back as `init.model` (else `MODEL_MISMATCH`, exit 4).

There is never a fallback to another model.

Refresh ownership equals `.codex/config.toml`: in an agy project an edited project-root copy is backed up, then replaced. A lasting project value needs a custom catalog (whole-file `.local` overlay or no mapping). A per-branch value is a committed edit, which the reviewer reads from that branch's worktree.

### Agent definition (`scripts/lib/agents.sh`, #335)

Pipe-separated records inside a marked block (`# >>> agent definition >>>` … `# <<< agent definition <<<`) that `refresh-assets.sh` repeats byte-for-byte; `tests/agent_definition.bats` diffs the two blocks.

| Field | Values | Meaning |
| --- | --- | --- |
| `id` | `^[a-z][a-z0-9-]*$`, never `none` | Identifier, equal to the CLI command name |
| `display` | text | `primary_agent` / `review_agent` display string and menu label |
| `command` | executable | CLI command |
| `install` | `always` \| `optional` | `always` agents are in every root scaffold (Claude, via its fixed plugin slot); `optional` agents get a `--<id>` flag and load `templates/<id>/plugin.sh` when installed |
| `reads_shared` | `true` \| `false` | Reads the shared `AGENTS.md` + `.agents/skills` |
| `destinations` | comma-separated refresh `dst` values | Refresh destinations owned by the agent; refreshed only while it is enabled |

Shipped, in definition order: `claude|Claude Code|claude|always|false|`, `codex|Codex CLI|codex|optional|true|.codex/config.toml` and `agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json,.tarnished/review-agy.json` (#336; second destination #339). Every agent destination has its source at `templates/<id>/<dst>`. The `post.sh` marker of an agent's CLI block is derived as `# <display> Setup`. The same block holds `SHARED_AGENT_DESTINATIONS=(".agents/skills")` and `AI_PROFILE_LEGACY_VALUES=("claude-main" "codex-main" "dual")`. `SHARED_AGENT_ASSETS_SOURCE="codex"` names the flavor directory that physically holds the shared sources.

**Selection invariants** (enforced by `agent_selection_resolve`): primary ∈ installed; reviewer is `none` or an installed agent ≠ primary; every `always` agent is installed; installed is in definition order; an unspecified reviewer is the first installed agent other than the primary (else `none`); `ai_profile` = `dual` only for the legacy dual selection, else `codex-main` iff primary is `codex`, else `claude-main` (so an `agy` primary projects to `claude-main`); `codex_enabled` = codex installed; `dual` installs nothing outside its frozen set (always agents + `codex`), so `--ai-profile dual --agy` is rejected (#336).

### `.tarnished/agent-profile.json` schema (agent and role binding, #261, extended #308, #335)

Flat JSON object. Written by `templates/agent-workflows/plugin.sh` and rendered by `replace_placeholders`. Not refresh-managed, so a downstream edit survives every container start — the property that lets a project retarget models without forking skill files.

| Key | Type | Required | Description |
| --- | --- | --- | --- |
| `ai_profile` | string | Yes | `claude-main` \| `codex-main` \| `dual` — a legacy projection of the selection (#335), never extended, so pre-#335 updaters and setups keep accepting it. Read back by `setup.sh::infer_scaffold_options`. |
| `primary_agent` | string | Yes | Human display name, e.g. `"Claude Code"`. Rendered from `{{AI_PRIMARY_AGENT}}`. Informational once `primary_agent_id` exists. |
| `review_agent` | string | Yes | Human display name, e.g. `"Codex CLI"`, `"Manual review"` for no configured reviewer. Rendered from `{{AI_REVIEW_AGENT}}`. |
| `primary_agent_id` | string | No (#335) | Agent id. Rendered from `{{AI_PRIMARY_AGENT_ID}}`. |
| `review_agent_id` | string | No (#335) | Agent id or `"none"`. Rendered from `{{AI_REVIEW_AGENT_ID}}`. |
| `installed_agents` | array of string | No (#335) | Agent ids in definition order. Template form `["{{AI_INSTALLED_AGENTS}}"]` — valid JSON unrendered; rendered by substituting the pre-quoted fragment `claude", "codex`. |
| `workflow_source` | string | Yes | Path to the agent-neutral workflow contracts, `.tarnished/workflows`. |
| `roles` | object | No | Role→binding map (#308). Absent on projects scaffolded before #308. |

**Shape rule (#335)**: the three identifier keys are present together or not at all, and they are always read **together with `ai_profile` of the same object**. When present, rendered, valid and consistent with `ai_profile`, they are authoritative for primary/review/installed and win over display strings, and `ai_profile == "dual"` additionally restores the dual selection. Dual and the `--codex --reviewer none` selection carry identical ids and differ only in `ai_profile`. Consistency: `dual` ⇒ primary `claude`, reviewer `none`, `codex` ∈ installed; `codex-main` ⇒ primary `codex`; `claude-main` ⇒ primary ≠ `codex`. Absent or unrendered keys mean the pre-#335 interpretation (display strings plus `ai_profile` and Codex evidence). A hand-edited profile with invalid or inconsistent identifier keys is treated as legacy with a warning by setup, so `ai_profile`, including `dual`, wins. Refresh treats a wrong type as "invalid agent profile; preserving installed capabilities" and does not check consistency.

**Legacy ↔ new mapping**. The table lists every selection of the #335 agent set, plus the `agy` selections named in #336. Further `agy` combinations, such as `--primary codex --agy`, follow from the same invariants.

| Selection (primary, reviewer, installed) | Produced by | `ai_profile` | `primary_agent` | `review_agent` | `codex_enabled` | ids (`primary`, `review`, `installed`) |
| --- | --- | --- | --- | --- | --- | --- |
| claude, none, {claude} | default, `--ai-profile claude-main`, `--primary claude`, `--reviewer none` | `claude-main` | Claude Code | Manual review | false | claude, none, [claude] |
| claude, codex, {claude, codex} | `--codex`, `--reviewer codex` | `claude-main` | Claude Code | Codex CLI | true | claude, codex, [claude, codex] |
| claude, none, {claude, codex} | `--codex --reviewer none` | `claude-main` | Claude Code | Manual review | true | claude, none, [claude, codex] |
| codex, claude, {claude, codex} | `--ai-profile codex-main`, `--primary codex` | `codex-main` | Codex CLI | Claude Code | true | codex, claude, [claude, codex] |
| codex, none, {claude, codex} | `--primary codex --reviewer none` | `codex-main` | Codex CLI | Manual review | true | codex, none, [claude, codex] |
| dual (legacy, not generalized) | `--ai-profile dual` | `dual` | Claude Code + Codex CLI | Cross-agent review | true | claude, none, [claude, codex] |
| claude, agy, {claude, agy} | `--agy`, `--reviewer agy` | `claude-main` | Claude Code | Antigravity CLI | false | claude, agy, [claude, agy] |
| claude, none, {claude, agy} | `--agy --reviewer none` | `claude-main` | Claude Code | Manual review | false | claude, none, [claude, agy] |
| agy, claude, {claude, agy} | `--primary agy`, `--primary agy --reviewer claude` | `claude-main` | Antigravity CLI | Claude Code | false | agy, claude, [claude, agy] |
| agy, none, {claude, agy} | `--primary agy --reviewer none` | `claude-main` | Antigravity CLI | Manual review | false | agy, none, [claude, agy] |
| agy, codex, {claude, codex, agy} | `--primary agy --reviewer codex` | `claude-main` | Antigravity CLI | Codex CLI | true | agy, codex, [claude, codex, agy] |
| codex, agy, {claude, codex, agy} | `--primary codex --reviewer agy` | `codex-main` | Codex CLI | Antigravity CLI | true | codex, agy, [claude, codex, agy] |
| claude, codex, {claude, codex, agy} | `--codex --agy` | `claude-main` | Claude Code | Codex CLI | true | claude, codex, [claude, codex, agy] |
| claude, agy, {claude, codex, agy} | `--codex --agy --reviewer agy` | `claude-main` | Claude Code | Antigravity CLI | true | claude, agy, [claude, codex, agy] |

Pre-#335 consumers read each new profile correctly: `ai_profile` is always legal, Codex evidence (`codex-main`/`dual`, `codex_enabled`, `.codex/config.toml`) is present exactly when Codex is installed, and `"Manual review"` is the string they already treat as "no configured reviewer". They map the display string `Antigravity CLI` to no configured reviewer, which is the safe reading; `agy` profiles always carry identifier keys, which current readers use.

`roles` recognizes four role keys — `orchestrator`, `designer`, `executor`, `external-reviewer` (#312 replaced `advisor` with `designer`):

| Field | Type | Description |
| --- | --- | --- |
| `roles.<role>.agent` | string | `"primary"` / `"review"` (indirections to the sibling fields), or a concrete agent identifier |
| `roles.<role>.model` | string \| null | Read only for `designer` and `executor`. A non-null value must be supported by the actual dispatcher. `null` uses Claude agent frontmatter then session inheritance for Claude dispatch, or active session model/effort for Codex-native dispatch. Absent on `external-reviewer`. |

`roles` values are deliberately **placeholder-free**. `primary_agent` / `review_agent` render to display strings — including `"Claude Code + Codex CLI"` and `"Manual review"` for the `dual` and no-reviewer selections — which are not dispatchable identifiers; `primary_agent_id` / `review_agent_id` are.

**Resolution contract** (identical across every consumer): resolve each role independently. An absent `roles` map or missing role uses the primary agent, except `external-reviewer`, which uses the review agent. `"primary"` / `"review"` resolve through the **role rule** (#335), which every shared text carries verbatim (`.tarnished/workflows/README.md` "Which role you hold", `.agents/skills/flow/references/execution.md`, `AGENTS.md`). Its steps, in order:

1. `ai_profile == "dual"` → the primary is the active session's agent, whichever installed agent it is.
2. Else `primary_agent_id` / `review_agent_id`.
3. Else the legacy display table: `Claude Code`→claude, `Codex CLI`→codex, `Claude Code + Codex CLI`→step 1, `Manual review`/`Cross-agent review`→no configured reviewer.
4. Else (absent or unrendered profile) the binding is unknown, and the session acts as primary for the user's request.

An agent that is not the primary focuses on independent review. Treat an unrendered `{{...}}` field as absent; do not discard valid sibling bindings. Unknown roles are ignored. Consumers report the binding source. Resolve the actual tool before applying a model override.

**Model binding by role**: the following table describes Claude-primary dispatch. Each role's model and reasoning effort are declared in the same file, its single channel. Codex-native primary roles use the active Codex session (`gpt-6.3-astra` / `high` by repository default); designer/executor inherit it unless a supported profile override is provided — Claude frontmatter `model:` and `effort:` apply to Claude dispatch only.

| Role | Execution | Model channel | Model | Effort channel | Effort |
| --- | --- | --- | --- | --- | --- |
| `orchestrator` | Inline — it *is* the session | `.claude/settings.json :: model` | `claude-fable-5-2` | `.claude/settings.json :: effortLevel` | `high` |
| `executor` | Delegated subagent | `.claude/agents/executor.md` frontmatter `model:` | `claude-sonnet-5-6` | `.claude/agents/executor.md` frontmatter `effort:` | `high` |
| `designer` | Delegated subagent | `.claude/agents/designer.md` frontmatter `model:` | `claude-opus-5-6[1m]` | `.claude/agents/designer.md` frontmatter `effort:` | `high` |
| `external-reviewer` | Separate vendor CLI or fresh context | Selected reviewer row's source in the `/review` reviewer table (Codex: `ISSUE_WORKTREE/.codex/config.toml :: model`; Antigravity CLI: `ISSUE_WORKTREE/.tarnished/review-agy.json :: model`, read by the runner, falling back to the saved `agy` label recorded as configured, else `default`) | Codex default: `gpt-6.3-astra`; Antigravity CLI default: `gemini-4-neon-high` (Gemini Neon (High)) | Same row (Codex: `.codex/config.toml :: model_reasoning_effort`; Antigravity CLI: `.tarnished/review-agy.json :: effort`, else `inherited`) | Codex default: `high`; Antigravity CLI default: `high` |

Accepted effort values differ by channel: `settings.json :: effortLevel` takes `low` \| `medium` \| `high` \| `xhigh` (`max` is not accepted for this key); agent frontmatter `effort:` takes `low` \| `medium` \| `high` \| `xhigh` \| `max`. `code-reviewer` (the `/review` fallback) carries neither `model:` nor `effort:` and inherits the session's model and effort.

For Claude-dispatched designer and executor roles the model precedence is `roles.<role>.model` when non-null → agent frontmatter `model:` → session inheritance. The effort precedence is `CLAUDE_CODE_EFFORT_LEVEL` (environment) → agent frontmatter `effort:` → session effort; effort has no profile level (`roles.<role>` carries no effort field), so a profile model override keeps the frontmatter effort. For Codex-native dispatch it is supported profile override → active Codex session model and reasoning effort. Overrides are vendor-specific; in `dual` mode keep them `null` when the profile is shared by both dispatchers. Reject an incompatible explicit override rather than passing a Claude model ID to Codex or translating it. Profile values are not refresh-managed; Claude agent defaults are refresh-managed.

The `orchestrator` is the active session, outside the subagent override chain. Claude session defaults — `model` and the top-level `effortLevel` — come from `.claude/settings.json`, under Claude Code's settings-scope order (native local `.claude/settings.local.json` outranks the shared project file). A per-model `modelSettings.<model-id>.effortLevel`, which `/effort` writes, takes precedence over the top-level `effortLevel`, so a developer's own `/effort` choice wins over the shipped default. The shipped file carries no `modelSettings`: it would repeat the model ID as a key that must be re-pinned in lockstep. Codex session defaults come from `.codex/config.toml`.

The Claude settings file is neither parity-checked by `verify-mirrors.sh` nor manifest-tracked (`MANIFEST_EXCLUDE_GLOBS`), but since #319 it is a whole-file refresh catalog target (`templates/claude/.claude/settings.json` → `.claude/settings.json`; differing live bytes are backed up first). It is replaced on container start and by root-inclusive `--upgrade`, and the workspace refreshes the same mapping from upstream, so the workspace and template copies are kept byte-identical by convention.

The `external-reviewer` is outside the subagent override chain: `roles.external-reviewer` carries no `model` or `reasoning_effort`. The selected reviewer owns those settings. Each external reviewer has exactly one declaration site, named by its table row: Codex `.codex/config.toml`; Antigravity CLI `.tarnished/review-agy.json`, read, validated and reported by `review-agy.sh` through its meta file, with `init.model` confirming a requested model; Claude-native: the session. No skill, script or profile repeats a reviewer model id. Record runtime-confirmed values when available and label configuration-only values as configured. Unknown legacy model fields are ignored.

The shipped defaults use pinned model IDs and literal effort levels. The Claude designer's `[1m]` suffix belongs to its Claude frontmatter configuration and is never passed to Codex. Availability of any configured model or suffix must be checked in the dispatcher runtime; a static configuration snapshot does not establish backend support.

**Parity constraint on the workspace copy**: `scripts/verify-mirrors.sh` enforces byte-identity of the workspace profile and `templates/agent-workflows/.tarnished/agent-profile.json`. The shipped primary-role model overrides remain `null`; unresolved display-name placeholders use the per-field fallback above. In-repo defaults come from the actual dispatcher: Claude agent frontmatter for delegated Claude roles and the active Codex session for Codex-native roles. Rendered downstream profiles can set supported vendor-specific overrides without changing refreshed skills.

**Forward compatibility**: unknown top-level keys are ignored, so adding roles or per-role fields is non-breaking. Unknown agent ids inside the identifier keys (e.g. a later agent read by an older updater) are ignored by refresh, which keeps evidence-based capabilities; setup treats them as invalid and falls back to the legacy fields.

### `scaffold_options` agent keys (#335)

Root-scope manifests written by scaffold, `--create-manifest` and (when the old manifest had them) `--upgrade` carry `primary_agent_id`, `review_agent_id` and `installed_agents` next to the legacy `ai_profile` / `codex_enabled`. `infer_scaffold_options` takes them from the rendered profile when valid, otherwise from the legacy mapping; module-scope options omit them. `manifest_options_valid` accepts both shapes. It rejects:

- unknown ids (ids validate against `agent_ids_json`, since installed ids select plugin paths);
- a non-array or duplicate `installed_agents`;
- primary = reviewer;
- primary ∉ installed;
- a partial set of identifier keys;
- ids inconsistent with `ai_profile`. For this it calls `agent_selection_from_options`, the same single implementation setup read-back uses, so a dual manifest can never read back as a non-dual selection.

Maintenance read-back order: manifest (ids + `ai_profile`) → target profile (ids + `ai_profile`) → legacy keys. Every Data Flow row round-trips to the identical selection (asserted by `tests/agent_selection.bats`).

## Generated-Artifact Contracts

The `.gitignore` produced by `update_gitignore()`, Codex's `plugin_post_copy` and `ensure_shared_agent_gitignore` (#335; the `.agents` block, marker text unchanged) is structured as a sequence of **marker-guarded blocks**. The marker (a comment line) is the keyed-on identity of the block; rewriting it without coordination would re-trigger the block-append on existing projects (a benign but visible side effect). The exact marker strings and block contents are defined in [api-spec.md](./api-spec.md) :: "Setup / Plugin Surface".

The same marker-guarded-block pattern (#263) governs:

- the language blocks appended to `post.sh`
- latex's TeX Live block
- since #325, the service OS-package blocks in `Dockerfile.dev`, and the
  core/codex/claude `post.sh` setup blocks placed by `post_sh_add_block`
- since #331, godot's `# >>> godot os-packages >>>` Dockerfile block, its
  `# Godot Engine Setup` `post.sh` block (also placed by `post_sh_add_block`)
  and its root gitignore block `# Godot (engine caches and export output)`
- since #336, the agy `# Antigravity CLI Setup` `post.sh` block (placed by
  `post_sh_add_block` before `# Claude Code Plugin Setup`) and the agy
  gitignore block `# Antigravity CLI (track workspace MCP config)`, which is
  appended after the shared `.agents` block

See api-spec.md :: "Language plugin contract" and "Generated install
contract". `mise.toml` uses key-level rather than block-level idempotency
(`mise_toml_ensure`, `mise_toml_has_key`).

### Host maintenance boundary (#316)

Setup and refresh require Bash 4.4+; BSD-like utilities are supported via portable root resolution/renames and a `shasum -a 256` fallback. Explicit project/source/staging/cache roots may resolve host ancestor aliases once, but symlink root leaves and all symlinks below each physical root are rejected. State/config paths are checked below that root, never individually canonicalized to bypass protection. Compare physical source/target roots before setup refresh writes. Check expected-current hashes immediately before mutation and verify installed ordinary-file bytes before recording success. Dry-run Git checks suppress optional index/lock writes.
