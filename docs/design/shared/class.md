# Class Diagram (Project-wide)

Cumulative class/type diagram for the Rust CLI, shell maintenance metadata, and the generated install contract. Snapshot — overwritten on every `/design` (NFR-1).

## Configuration types

```mermaid
classDiagram
    class ProjectConfig {
        +default_project: ProjectReference
        +field_defaults: HashMap~String, String~
        +schedule_defaults: Option~ScheduleDefaults~
        +pr_status: Option~PrStatusConfig~
        +label_projects: HashMap~String, LabelProjectConfig~
        +load_with_path(path: Option~PathBuf~) ProjectConfig
        +get_field_default(field: str) Option~String~
        +get_pr_open_status() Option~String~
    }

    class ProjectReference {
        +owner: String
        +number: u32
    }

    class LabelProjectConfig {
        +owner: String
        +number: u32
        +field_defaults: HashMap~String, String~
    }

    class ScheduleDefaults {
        +iteration: Option~String~
        +start: Option~String~
        +end: Option~String~
    }

    class PrStatusConfig {
        +on_open: Option~String~
    }

    class TagConfig {
        +versioning: Option~VersioningSection~
        +default_bump: Option~BumpType~
    }

    class VersioningSection {
        +branch_prefixes: BranchPrefixes
    }

    class BranchPrefixes {
        +major: Vec~String~
        +minor: Vec~String~
        +patch: Vec~String~
    }

    class BumpType {
        <<enum>>
        Major
        Minor
        Patch
        Rc
    }

    ProjectConfig "1" --> "1" ProjectReference : default_project
    ProjectConfig "1" --> "0..*" LabelProjectConfig : label_projects
    ProjectConfig "1" --> "0..1" ScheduleDefaults : schedule_defaults
    ProjectConfig "1" --> "0..1" PrStatusConfig : pr_status
    TagConfig "1" --> "0..1" VersioningSection : versioning
    VersioningSection "1" --> "1" BranchPrefixes : branch_prefixes
    TagConfig --> BumpType : default_bump
```

## GitHub types

```mermaid
classDiagram
    class GetIssueResponse {
        +node_id: String
        +number: u64
        +title: String
        +body: Option~String~
        +html_url: String
        +labels: Vec~IssueLabel~
    }

    class IssueLabel {
        +name: String
    }

    class ProjectV2 {
        +id: String
        +number: u32
        +title: String
        +fields: Vec~ProjectField~
    }

    class ProjectField {
        +id: String
        +name: String
        +data_type: String
    }

    GetIssueResponse "1" --> "0..*" IssueLabel : labels
    ProjectV2 "1" --> "0..*" ProjectField : fields
```

## CLI command + clients

```mermaid
classDiagram
    class IssueCommands {
        +execute_link(config, number, overrides) Result
        -link_issue_to_project(client, config, project_config, node_id) Result
    }

    class GitHubClient {
        +get_issue(owner, repo, number) GetIssueResponse
        +get_project(owner, number) ProjectV2
        +add_issue_to_project_with_defaults(project, node_id, project_config, verbose) String
    }

    class Config {
        +verbose: bool
        +project_config_path: Option~PathBuf~
    }

    IssueCommands --> GitHubClient : uses
    IssueCommands --> ProjectConfig : reads via Config
    IssueCommands --> Config : injected
    GitHubClient --> GetIssueResponse : returns
    GitHubClient --> ProjectV2 : returns
```

## Foundation ownership metadata

```mermaid
classDiagram
    class DownstreamProject
    class ManifestV2 {
        +scaffold_options
        +files: installed helper hashes
    }
    class RefreshConfig {
        +managed_paths
        +use_default_managed_paths
    }
    class RefreshState {
        +schema_version
    }
    class ZedProjectSettings {
        +terminal_shell
        +file_scan_exclusions
        +languages
        +lsp
    }
    DownstreamProject --> ZedProjectSettings : owns outright (#323)
    class MiseConfig {
        +tools
        +env
        +settings
    }
    DownstreamProject --> MiseConfig : owns outright (#325)
    class ReplacementBackup {
        +run_directory
        +original_relative_path
        +verified_original_bytes
    }
    DownstreamProject --> ReplacementBackup : retains privately
    class InstalledAsset {
        +destination
        +mapping_src
        +mapping_dst
        +repo_url
        +installed_hash
        +origin
        +commit
    }
    DownstreamProject --> ManifestV2
    DownstreamProject --> RefreshConfig : owns choices
    DownstreamProject --> RefreshState
    RefreshState "1" --> "0..*" InstalledAsset
    RefreshConfig --> InstalledAsset : constrains active mappings
```

## Generated install contract (#325, #331, #335)

Shell-side structure of the three install layers. "Classes" are files; methods
are their entry functions. Arrows read "uses" unless labelled. File mapping:
`CommonSh` = `scripts/lib/common.sh`; `CorePlugin`/`ClaudePlugin`/`CodexPlugin`/`AgyPlugin`
= `templates/{core,claude,codex,agy}/plugin.sh`; `ReviewAgySh` =
`.claude/scripts/review-agy.sh` (#336); `AgyMcpConfig` = the generated
`.agents/mcp_config.json`; `AgyReviewConfig` = the generated
`.tarnished/review-agy.json` (#339); `LanguagePlugin` =
`templates/languages/{python,node,rust,go,deno}/plugin.sh`; `LatexPlugin` =
`templates/languages/latex/plugin.sh`; `GodotPlugin` =
`templates/languages/godot/plugin.sh` (#331; also a `LanguagePlugin`);
`ServicePlugin` = `templates/services/{postgresql,mysql}/plugin.sh`;
`DockerfileDev`, `MiseConfig`, `PostSh`, `ClaudeSettings`, `DevcontainerJson`,
`GodotGuiOverlay` = the generated `docker/Dockerfile.dev`, `mise.toml`,
`.devcontainer/scripts/post.sh`, `.claude/settings.json`,
`.devcontainer/devcontainer.json`, `docker-compose.godot-gui.yml`;
`Setup*` / `NpmGlobalCli` = the `.devcontainer/scripts/*.sh` helpers of the
same names.

```mermaid
classDiagram
    class CommonSh {
        <<library>>
        +mise_toml_ensure(file, section, key, value) int
        +mise_toml_has_key(file, section, key) int
        +dockerfile_add_os_packages(dockerfile, block_id, packages) int
        +post_sh_add_block(post_sh, marker, before_markers) int
        +merge_devcontainer_json(base, overlay, out) int
        +merge_claude_settings(base, overlay, out) int
        +install_shared_agent_assets(target, agent_id, templates_root) int
        +ensure_shared_agent_gitignore(target, agent_id) int
        +replace_placeholders(target, name, profile, primary, review, primary_id, review_id, installed) int
    }
    class AgentsSh {
        <<library>>
        +AGENT_DEFINITIONS: id|display|command|install|reads_shared|destinations
        +SHARED_AGENT_DESTINATIONS
        +AI_PROFILE_LEGACY_VALUES
        +agent_ids()
        +agent_optional_ids()
        +agent_is_known(id) int
        +agent_field(id, field)
        +agent_postsh_marker(id)
        +agent_optional_postsh_markers()
        +agent_selection_resolve(primary, reviewer, ai_profile, installs) json
        +agent_selection_from_legacy(ai_profile, codex_enabled) json
        +agent_selection_from_options(json, codex_evidence) json
    }
    class AgentSelection {
        <<value>>
        +primary
        +review
        +installed[]
        +ai_profile
        +codex_enabled
        +primary_display
        +review_display
        +dual
    }
    class RefreshAssetsSh {
        <<helper>>
        +agent definition block (byte-identical copy)
        +agent_enabled(id)
        +legacy_codex_evidence()
        +shared_assets_enabled()
        +path_gated_off(path)
        +row_gated_off(row)
        +derived agent destination rows
    }
    class ReviewAgySh {
        <<helper>>
        +probe() 0|3
        +run(worktree, prompt_file, meta_file, timeout) 0|4|5
        +resolve_review_config(worktree) absent|unreadable|valid|invalid
        +session settings (deny rules)
        +git fingerprint
        +ctime change scan (worktree and git dirs)
        +init permission_mode check
        +init.model == requested model check
    }
    class AgyReviewConfig {
        <<generated file>>
        +model: string|null
        +effort: none|low|medium|high|xhigh|max|null
        +comment key: string, ignored
    }
    class AgyPlugin {
        <<plugin>>
        +plugin_copy(target)
        +plugin_post_copy(target)
    }
    class SetupAgy {
        <<helper>>
        +setup_agy()
        +AGY_INSTALLER_URL
    }
    class AgyMcpConfig {
        <<generated file>>
        +mcpServers.context7
    }
    class CorePlugin {
        <<plugin>>
        +plugin_copy(target)
        +plugin_post_copy(target)
    }
    class LanguagePlugin {
        <<plugin>>
        +plugin_post_copy_shared(root)
        +plugin_post_copy_module(dir, name)
    }
    class LatexPlugin {
        <<plugin>>
        +plugin_dockerfile(target)
    }
    class GodotPlugin {
        <<plugin>>
        +GODOT_GUI_ENABLED: bool
        +plugin_interactive_setup()
        +plugin_copy(target)
        +plugin_dockerfile(target)
        +plugin_post_copy_shared(root)
        +plugin_post_copy_module(dir, name)
    }
    class DevcontainerJson {
        <<generated file>>
        +dockerComposeFile
        +customizations
    }
    class GodotGuiOverlay {
        <<generated file>>
        +WSLg volumes
        +dxg device
        +WSLg environment
    }
    class ServicePlugin {
        <<plugin>>
        +plugin_dockerfile(target)
        +plugin_post_copy(target)
    }
    class ClaudePlugin {
        <<plugin>>
        +plugin_post_copy(target)
    }
    class CodexPlugin {
        <<plugin>>
        +plugin_copy(target)
        +plugin_post_copy(target)
    }
    class DockerfileDev {
        <<generated file>>
        +ARG MISE_VERSION
        +root OS packages
        +SHELL anchor
        +mise runtime layer
    }
    class MiseConfig {
        <<generated file>>
        +tools
        +env
    }
    class PostSh {
        <<generated file>>
        +mise Runtime Setup
        +Claude Code Setup
        +Codex CLI Setup
        +Antigravity CLI Setup
        +Claude Code Plugin Setup
    }
    class SetupMise {
        <<helper>>
        +setup_mise()
    }
    class NpmGlobalCli {
        <<library>>
        +install_npm_global_cli(name, pkg, cmd)
    }
    class SetupClaude {
        <<helper>>
        +setup_claude()
    }
    class SetupCodex {
        <<helper>>
        +setup_codex()
    }
    class SetupPlugins {
        <<helper>>
        +setup_plugins()
        +is_claude_authenticated()
    }
    class ClaudeSettings {
        <<generated file>>
        +extraKnownMarketplaces
        +enabledPlugins
    }

    CorePlugin --> CommonSh
    LanguagePlugin --> CommonSh
    ServicePlugin --> CommonSh
    ClaudePlugin --> CommonSh
    CodexPlugin --> CommonSh : shared .agents assets + gitignore
    AgyPlugin --> CommonSh : shared .agents assets + gitignore + devcontainer merge
    AgyPlugin --> AgyMcpConfig : copy_with_confirm
    AgyPlugin --> DevcontainerJson : remoteEnv PATH overlay
    AgyPlugin --> PostSh : Antigravity block before plugins
    PostSh --> SetupAgy
    RefreshAssetsSh --> AgyMcpConfig : refreshed only while ids name agy
    ReviewAgySh ..> AgyMcpConfig : agy may load (documented-only)
    AgyPlugin --> AgyReviewConfig : copy_with_confirm
    RefreshAssetsSh --> AgyReviewConfig : refreshed only while ids name agy
    ReviewAgySh --> AgyReviewConfig : reads + validates from the reviewed worktree
    CommonSh --> AgentsSh : sources
    AgentsSh --> AgentSelection : produces
    RefreshAssetsSh ..> AgentsSh : parity-tested copy of definition block
    CorePlugin --> MiseConfig : seeds node
    LanguagePlugin --> MiseConfig : mise_toml_ensure
    LatexPlugin --> DockerfileDev : TeX Live block
    ServicePlugin --> DockerfileDev : os-packages block
    LanguagePlugin <|-- GodotPlugin
    GodotPlugin --> CommonSh
    GodotPlugin --> DockerfileDev : godot os-packages block
    GodotPlugin --> MiseConfig : tool_alias + tools + env
    GodotPlugin --> PostSh : Godot block before agent CLI blocks
    GodotPlugin --> GodotGuiOverlay : copies (inert)
    GodotPlugin --> DevcontainerJson : appends overlay on opt-in
    DevcontainerJson --> GodotGuiOverlay : dockerComposeFile entry activates
    CorePlugin --> PostSh : mise + Claude blocks
    CodexPlugin --> PostSh : Codex block before plugins
    ClaudePlugin --> PostSh : plugin block
    ClaudePlugin --> ClaudeSettings : merge keeps plugin keys
    DockerfileDev --> MiseConfig : COPY + mise install
    PostSh --> SetupMise
    PostSh --> SetupClaude
    PostSh --> SetupCodex
    PostSh --> SetupPlugins
    SetupMise --> MiseConfig : mise install
    SetupClaude --> NpmGlobalCli
    SetupCodex --> NpmGlobalCli
    SetupPlugins --> ClaudeSettings : reads enabledPlugins
```

## Notes

- `LabelProjectConfig` keys (in `ProjectConfig.label_projects`) are issue-label names; values are independent project + field defaults (#230).
- `BranchPrefixes` is the canonical internal struct; `VersioningSection` (Format B) deserializes directly into it, while a custom deserializer collapses Format A (`branches: [{prefix, bump}]`) into the same shape (#228).
- `BumpType::Rc` is the default when no branch prefix matches.
- `IssueCommands::link_issue_to_project` accepts a `ProjectConfig` so it can be reused for both default and label-routed links (#230 refactor).
- `MiseConfig` (`<project>/mise.toml`, #325) has the same ownership shape as `ZedProjectSettings`: seeded at scaffold time (core template + `mise_toml_ensure` entries) and then developer-owned, with no edge to `ManifestV2`, `RefreshConfig` or `RefreshState`. The helper scripts that consume it (`setup_mise.sh` etc.) *are* manifest-eligible; the file they read is not.
- `AgentsSh` (`scripts/lib/agents.sh`, #335) is a leaf: it depends only on the `print_*` helpers and `jq`. `RefreshAssetsSh` is standalone (no sourcing), so its dependency on the definition is a byte-identical copy of the marked block, checked by `tests/agent_definition.bats` — drawn dashed. An optional agent's plugin (`templates/<id>/plugin.sh`, e.g. `CodexPlugin`) reaches shared `.agents` assets only through `CommonSh`; ownership is by capability (`reads_shared`), not by flavor.
- In the install-contract diagram, `npm_global_cli.sh` is a library sourced by two entry helpers, not a `post.sh` entry itself. `post.sh` order (mise → Claude Code → languages → Codex → Antigravity CLI → plugins) is enforced by `post_sh_add_block`, not by plugin load order. `SetupAgy` (#336) has no edge to `NpmGlobalCli` or `MiseConfig`: it runs the official installer into `~/.local/bin` and never executes `agy`.
- `ReviewAgySh` (#336) has no edge to `AgentsSh` or `CommonSh`. It is a standalone, refresh-managed Claude script that `/review` runs from the session's project root, so it exists in every project whichever agent is primary. Its contract (probe, session deny settings, success predicate with the `init` permission-mode check and the complete verdict line, and change detection by git fingerprint plus ctime scan over the worktree and its git directories) is in api-spec.md :: "`/review` reviewer table". Since #339 it reads `AgyReviewConfig` from the reviewed worktree, not from the session's project root. That file is the single declaration site of the `agy` review model and effort. The runner validates it before use, passes the values as `--model` / `--effort`, and requires `init.model` to echo a requested model. `AgyReviewConfig` is never read by `agy` itself.
- `GodotPlugin` (#331) is the only language plugin with `plugin_interactive_setup` and one of two (with `LatexPlugin`) with `plugin_dockerfile`. `GodotGuiOverlay` is developer-owned and has no edge to `ManifestV2` or the refresh types. Its only consumer is Docker Compose, through the `dockerComposeFile` entry in `DevcontainerJson`. The plugin never merges it into `docker-compose.yml`.
- `ZedProjectSettings` (`<project>/.zed/settings.json`, #323) is drawn as a direct child of `DownstreamProject` with no edge to `ManifestV2`, `RefreshConfig` or `RefreshState`: it is written once at scaffold time by `apply_zed_assets` and then wholly developer-owned — not an AI asset (no `refresh.json` mapping) and outside `_manifest_path_eligible`, so no maintenance path reads, rewrites or prunes it. The absence of those edges is the ownership statement.
