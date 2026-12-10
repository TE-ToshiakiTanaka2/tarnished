#!/bin/bash
# =============================================================================
# Devcontainer Boilerplate Setup Script
# =============================================================================
# This script creates a new Devcontainer environment for your project.
#
# Usage:
#   ./setup.sh                    # Interactive mode
#   ./setup.sh --help             # Show help
#   ./setup.sh --dry-run          # Preview without creating files
#   ./setup.sh my-project         # Non-interactive mode with project name
#   ./setup.sh --lang rust        # Select specific language
#   ./setup.sh --github-actions   # Include GitHub Project integration
#
# Remote Execution:
#   curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash
#   curl -fsSL ... | bash -s -- [OPTIONS] [PROJECT_NAME]
#
# =============================================================================

# =============================================================================
# Remote Execution Bootstrap
# =============================================================================

# Associative-array provenance uses modern Bash, including on macOS hosts.
# Check before remote bootstrap or any project writes.
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    printf '[ERROR] Tarnished setup requires Bash 4.4 or newer; run it with an installed modern Bash.\n' >&2
    exit 1
fi

REMOTE_REPO_URL="${DEVCONTAINER_REPO_URL:-https://github.com/TE-ToshiakiTanaka2/tarnished.git}"
REMOTE_BRANCH="${DEVCONTAINER_BRANCH:-develop}"

# Check if running from pipe (curl | bash)
if [[ -z "${BASH_SOURCE[0]}" ]] || [[ "${BASH_SOURCE[0]}" == "-" ]] || [[ ! -f "${BASH_SOURCE[0]}" ]]; then
    echo "============================================================="
    echo "  Devcontainer Boilerplate - Remote Execution"
    echo "============================================================="
    echo ""

    # Check for git
    if ! command -v git &> /dev/null; then
        echo "Error: git is required for remote execution"
        echo "Please install git and try again:"
        echo "  Ubuntu/Debian: sudo apt-get install git"
        echo "  macOS:         brew install git"
        exit 1
    fi

    # Create temporary directory
    BOOTSTRAP_TEMP_DIR=$(mktemp -d)

    # Cleanup function
    cleanup_bootstrap() {
        if [[ -n "${BOOTSTRAP_TEMP_DIR:-}" ]] && [[ -d "$BOOTSTRAP_TEMP_DIR" ]]; then
            rm -rf "$BOOTSTRAP_TEMP_DIR"
        fi
    }

    # Register cleanup trap
    trap cleanup_bootstrap EXIT

    # Clone repository
    echo "Downloading setup files..."
    if ! git clone --depth 1 --branch "$REMOTE_BRANCH" --quiet "$REMOTE_REPO_URL" "$BOOTSTRAP_TEMP_DIR"; then
        echo "Error: Failed to download setup files"
        echo "Please check your network connection and try again"
        exit 1
    fi

    echo "Starting setup..."
    echo ""

    # `< /dev/null` keeps the outer `curl | bash` pipe from being inherited
    # across exec — otherwise curl hits EPIPE on its residual write and
    # prints `curl: (23) Failure writing output to destination` (#276).
    exec bash "$BOOTSTRAP_TEMP_DIR/setup.sh" "$@" < /dev/null
fi

set -e

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TEMPLATES_DIR="${SCRIPT_DIR}/templates"

# Source common library
source "${SCRIPT_DIR}/scripts/lib/common.sh"

# =============================================================================
# Global Variables
# =============================================================================

# Plugin tracking
declare -a LOADED_PLUGINS=()
declare -a PLUGIN_NAMES=()

# Language selection
declare -a SELECTED_LANGUAGES=()
declare -a AVAILABLE_LANGUAGES=("rust" "python" "node" "deno" "latex" "go" "godot")
declare -A LANGUAGE_DISPLAY_NAMES=(
    ["rust"]="Rust"
    ["python"]="Python"
    ["node"]="Node.js/TypeScript"
    ["deno"]="Deno"
    ["latex"]="LaTeX"
    ["go"]="Go"
    ["godot"]="Godot (GDScript + C#)"
)

# Service selection
declare -a SELECTED_SERVICES=()
declare -a AVAILABLE_SERVICES=("postgresql" "mysql" "redis" "celery")
declare -A SERVICE_DISPLAY_NAMES=(
    ["postgresql"]="PostgreSQL 16"
    ["mysql"]="MySQL 8.0"
    ["redis"]="Redis 7"
    ["celery"]="Celery Worker + Beat (requires Python + Redis)"
)

# Feature flags
GITHUB_ACTIONS_ENABLED=false
AUTO_TAG_ENABLED=false
CODEX_ENABLED=false
ZED_ENABLED=false
AI_PROFILE="claude-main"
AI_PROFILE_SET=false
AI_PRIMARY_AGENT="Claude Code"
AI_REVIEW_AGENT="Manual review"
# Agent selection (#335). Raw CLI inputs (empty = unspecified) ...
AI_PRIMARY_REQUESTED=""
AI_REVIEW_REQUESTED=""
declare -a AI_INSTALL_REQUESTED=()
# ... and the resolved selection, written only by apply_agent_selection
# together with the legacy projections above.
AI_PRIMARY_ID="claude"
AI_REVIEW_ID="none"
declare -a AI_INSTALLED_AGENTS=("claude")
# Set by run_upgrade; read by stage_render_placeholders. The scaffold-path
# TARGET_DIR is never assigned in upgrade mode.
UPGRADE_TARGET_DIR=""
POSTGRESQL_ENABLED=false
MYSQL_ENABLED=false
REDIS_ENABLED=false
CELERY_ENABLED=false
DRY_RUN=false
SKIP_CONFIRM=false

# Monorepo mode (#263)
MONOREPO_MODE=false
IS_ADD_MODULE_MODE=false
MISE_TOML_CHANGED=false
ADD_MODULE_NAME=""
ADD_MODULE_LANG=""
declare -a MODULES=()

# Manifest modes (#265). Mutually exclusive with each other and with the
# scaffold modes (single / monorepo init / add-module).
CREATE_MANIFEST_MODE=false
UPGRADE_MODE=false
REFRESH_MODE=false
FROM_VERSION=""
TARGET_VERSION=""
FORCE=false
PRUNE_ENABLED=false
SHARED_ONLY=false
declare -a UPGRADE_MODULES=()

# Core plugins that are always loaded in root scaffold modes
declare -a CORE_PLUGINS=("core" "agent-workflows" "claude")

# =============================================================================
# Help Function
# =============================================================================

# Print the "Available Agents" help section from the agent definition (#335):
# every agent with its display name, then the generated install flag of each
# optional agent.
show_help_agents() {
    local id
    echo "Available Agents:"
    while IFS= read -r id; do
        if [[ "$(agent_field "$id" install)" == "always" ]]; then
            printf '    %-19s %s (always installed)\n' "$id" "$(agent_field "$id" display)"
        else
            printf '    %-19s %s\n' "$id" "$(agent_field "$id" display)"
        fi
    done < <(agent_ids)
    while IFS= read -r id; do
        printf '    %-19s Install %s (optional agent; no role by itself)\n' \
            "--${id}" "$(agent_field "$id" display)"
    done < <(agent_optional_ids)
    echo ""
}

show_help() {
    cat << 'EOF'
Devcontainer Boilerplate Setup Script

Usage:
    ./setup.sh [OPTIONS] [PROJECT_NAME]

Prerequisites:
    - Git repository cloned (e.g., via ghq)
    - 'origin' remote configured
    - GitHub CLI (gh) installed
    - jq and awk

Install contract of the generated devcontainer (no devcontainer features):
    - Language runtimes (node, python, rust, go, deno, ...) are declared in
      mise.toml and installed by mise; edit a version there, then run
      'mise install' or rebuild the container.
    - OS packages (git, gh, database clients, TeX Live) are installed by
      docker/Dockerfile.dev.
    - Agent CLIs (Claude Code and each installed optional agent) are installed by
      .devcontainer/scripts/setup_*.sh (run from post.sh); Claude Code plugins
      are declared in .claude/settings.json.

Options:
    -h, --help          Show this help message
    -d, --dry-run       Preview files without creating them
    -y, --yes           Skip confirmation prompts
    --lang <language>   Select language template (can be specified multiple times in
                        single mode; in monorepo mode use --module instead)
    --monorepo          Enable monorepo mode for fresh init (#263)
    --module <name>:<lang>
                        Define a monorepo module. Repeatable. Implies --monorepo. (#263)
    --add-module <name> Add a single module to an existing monorepo. Pair with --lang.
                        Auto-detected when CWD already contains modules.json. (#263)
    --<agent>           Install an optional agent without a role (see Available
                        Agents; e.g. --codex)
    --primary <agent>   Primary agent (see Available Agents; default: claude).
                        Implies the agent is installed.
    --reviewer <agent|none>
                        External reviewer, or none for no configured reviewer
                        (/review then resolves by availability). An agent
                        implies installation and must differ from --primary.
                        Default: the first other installed agent, else none.
    --zed               Add Zed editor support (customizations.zed +
                        .zed/settings.json) alongside the VS Code setup
    --ai-profile <profile>
                        Legacy AI workflow profile; --primary/--reviewer may
                        only restate it, and dual excludes both:
                          claude-main (default)  = --primary claude
                          codex-main             = --primary codex
                          dual                   = Claude Code + Codex CLI,
                                                   cross-agent review
    --postgresql        Include PostgreSQL database service
    --mysql             Include MySQL database service
    --redis             Include Redis cache/broker service
    --celery            Include Celery task queue (auto-enables Redis, requires Python)
    --github-actions    Include GitHub Project integration (requires erd CLI)
    --overwrite         Overwrite existing files without confirmation
    --refresh           Update distributed AI assets/settings with verified backups.
                        A bare rerun in an existing Tarnished project does this.
    --create-manifest   Adopt exact delivered runtime-helper matches into a v2
                        provenance manifest. Project source/settings are not owned.
    --from-version <ref>
                        Compare actual distribution bytes at this reference.
                        Default: the invoked checkout. Only with --create-manifest.
    --upgrade           Update root AI assets/settings and proven runtime helpers.
                        Backs up replaced AI files; preserves application files.
    --target-version <ref>
                        Target git ref (tag, branch, or commit) of upstream
                        tarnished for --upgrade. When omitted: under remote
                        execution (curl|bash) the bootstrap clone of
                        ${REMOTE_BRANCH} HEAD is used; under local execution
                        the current SCRIPT_DIR checkout is used. Pass an
                        explicit ref for deterministic behavior. (#265)
    --shared-only       Restrict --upgrade to the root-level (shared) manifest.
                        Has no effect on single-mode targets. (#265)
    --prune             Delete tracked files removed upstream and unedited
                        locally. Without this flag, such files are left in
                        place and reported as a warning. (#265)
    --force             Bypass only --upgrade's clean-tree precondition;
                        ownership and local-edit protection still apply.

Arguments:
    PROJECT_NAME        Name for your project (optional, will prompt if not provided)

Available Languages:
    rust                Rust
    python              Python (uv, ruff, mypy, pytest)
    node                Node.js/TypeScript (pnpm, Biome, Vitest)
    deno                Deno (built-in fmt, lint, test)
    go                  Go (gofmt, golangci-lint, gotestsum)
    latex               LaTeX (TeX Live, latexmk, LaTeX Workshop)
    godot               Godot 4 .NET (GDScript + C#, gdtoolkit, GUT/export CI; WSLg GUI opt-in: GODOT_GUI=true)

Available Services:
    postgresql          PostgreSQL 16 database (psql client via Dockerfile.dev)
    mysql               MySQL 8.0 database (mysql client via Dockerfile.dev)
    redis               Redis 7 cache/broker with redis-cli client
    celery              Celery Worker + Beat task queue (requires Python + Redis)

EOF
    show_help_agents
    cat << 'EOF'
Examples:
    # Single-project mode (default)
    ./setup.sh                              # Interactive mode
    ./setup.sh my-project                   # Create project named 'my-project'
    ./setup.sh --dry-run my-app             # Preview what would be created
    ./setup.sh --lang rust                  # Rust only
    ./setup.sh --lang rust --lang python    # Rust + Python
    ./setup.sh --lang rust --postgresql     # Rust with PostgreSQL
    ./setup.sh --lang python --celery       # Python with Celery + Redis (auto-enabled)
    ./setup.sh --lang rust --github-actions # Rust with GitHub Project integration
    ./setup.sh --lang go                    # Go only
    ./setup.sh --lang go --github-actions   # Go with GitHub Project integration
    ./setup.sh --lang godot                 # Godot 4 (GDScript + C#), headless
    GODOT_GUI=true ./setup.sh --lang godot -y   # WSL2: also run the Godot editor GUI
    ./setup.sh --primary codex              # Codex primary + Claude Code reviewer
    ./setup.sh --codex                      # Claude primary + Codex reviewer
    ./setup.sh --primary claude --reviewer none
                                            # Claude only, no configured reviewer
    ./setup.sh --codex --reviewer none      # Install Codex CLI without a review role
    ./setup.sh --agy                        # Claude primary + Antigravity CLI reviewer
    ./setup.sh --primary agy --reviewer claude
                                            # Antigravity CLI primary + Claude Code reviewer
    ./setup.sh --primary codex --reviewer agy
                                            # Codex primary + Antigravity CLI reviewer
    ./setup.sh --lang rust --zed            # Rust, openable in VS Code or Zed
    ./setup.sh my-project --lang rust -y    # Non-interactive mode

    # Monorepo mode (#263)
    ./setup.sh --monorepo                   # Interactive: define modules in a loop
    ./setup.sh --monorepo --module jing:python --module kir:node
                                            # Two-module init (Python + Node)
    ./setup.sh --monorepo --module foo:python --postgresql --redis -y
                                            # Init with shared services

    # Add module to an existing monorepo (#263)
    ./setup.sh --add-module anisette --lang python -y
    ./setup.sh                              # Auto-detected if CWD has modules.json

    # Bootstrap a manifest for an existing project (#265)
    ./setup.sh --create-manifest --from-version v0.0.74 -y
    ./setup.sh --create-manifest -y         # compares against the invoked checkout

    # Upgrade an existing scaffolded project (#265)
    ./setup.sh --upgrade -y                 # Latest develop
    ./setup.sh --upgrade --target-version v0.0.76 -y
    ./setup.sh --upgrade --dry-run          # Preview without writes
    ./setup.sh --upgrade --shared-only -y   # Monorepo: only shared assets
    ./setup.sh --upgrade --module backend -y
    ./setup.sh --upgrade --prune -y         # Also delete files removed upstream
    ./setup.sh --upgrade --force -y         # Bypass clean-tree check

Generated Files:
    .devcontainer/
        devcontainer.json           # VS Code Devcontainer configuration
        scripts/
            post.sh                 # Post-creation setup script
    docker/
        Dockerfile.dev              # Development Docker image
    docker-compose.yml              # Docker Compose configuration
    .tarnished/workflows/           # Shared agent workflow source
    .claude/                        # Claude Code projection (when installed)
    .codex/                         # Codex CLI projection (when installed)
    .agents/skills/                 # Shared lifecycle skills (agents that read .agents)
    CLAUDE.md / AGENTS.md           # Agent-specific entrypoints

Remote Execution:
    Run directly from GitHub without cloning first:

    curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash

    With options:
    curl -fsSL ... | bash -s -- --lang rust --github-actions

    Requirements: git, curl, jq

EOF
}

# =============================================================================
# GitHub Operations Functions
# =============================================================================

check_gh_auth() {
    print_info "Checking GitHub CLI authentication..."

    if ! command -v gh &> /dev/null; then
        print_error "GitHub CLI (gh) is not installed"
        print_info "Please install: https://cli.github.com/"
        return 1
    fi

    if ! gh auth status </dev/null &>/dev/null; then
        print_warning "GitHub CLI is not authenticated"
        print_info "Starting authentication flow..."
        if ! gh auth login </dev/tty; then
            print_error "GitHub authentication failed"
            return 1
        fi
    fi

    print_success "GitHub CLI authenticated"
    return 0
}

setup_develop_branch() {
    print_info "Setting up develop branch..."

    if ! git rev-parse --git-dir &>/dev/null; then
        print_error "Not a git repository"
        return 1
    fi

    if ! git remote get-url origin &>/dev/null; then
        print_error "No 'origin' remote configured"
        return 1
    fi

    print_info "Fetching latest from remote..."
    git fetch origin 2>/dev/null || true

    if git show-ref --verify --quiet refs/heads/develop; then
        print_info "Develop branch exists locally, checking out..."
        git checkout develop
    elif git show-ref --verify --quiet refs/remotes/origin/develop; then
        print_info "Develop branch exists on remote, checking out..."
        git checkout -b develop origin/develop
    else
        print_info "Creating new develop branch..."
        git checkout -b develop
    fi

    print_success "Now on develop branch"
    return 0
}

set_default_branch() {
    print_info "Setting develop as default branch on GitHub..."

    if gh repo edit --default-branch develop </dev/null 2>/dev/null; then
        print_success "Default branch set to develop"
    else
        print_warning "Could not set default branch (insufficient permissions or not a GitHub repo)"
        if git push -u origin develop 2>/dev/null; then
            print_success "Develop branch pushed to remote"
        else
            print_warning "Could not push to remote"
        fi
    fi

    return 0
}

setup_github_labels() {
    print_info "Setting up GitHub labels..."

    local -a labels=(
        "feature|0E8A16|New feature"
        "bugfix|D73A4A|Bug fix"
        "patch|FBCA04|Small changes"
        "refactor|1D76DB|Code refactoring"
        "documentation|0075CA|Documentation"
    )

    local created=0
    local skipped=0

    for label_def in "${labels[@]}"; do
        IFS='|' read -r name color description <<< "$label_def"

        if gh label create "$name" --color "$color" --description "$description" </dev/null 2>/dev/null; then
            print_success "  Created label: $name"
            ((created++)) || true
        else
            ((skipped++)) || true
        fi
    done

    if [[ $created -gt 0 ]]; then
        print_success "Created $created label(s), skipped $skipped existing"
    else
        print_info "All labels already exist ($skipped skipped)"
    fi

    return 0
}

auto_commit() {
    local message="$1"

    if git diff --quiet && git diff --cached --quiet && [[ -z "$(git ls-files --others --exclude-standard)" ]]; then
        print_info "No changes to commit"
        return 0
    fi

    git add -A
    if git commit -m "$message" 2>/dev/null; then
        print_success "Committed: $message"
    else
        print_info "Nothing to commit"
    fi

    return 0
}

setup_github_repository() {
    print_section "GitHub Repository Setup"

    if ! check_gh_auth; then
        print_error "GitHub setup failed: authentication required"
        return 1
    fi

    if ! setup_develop_branch; then
        print_error "GitHub setup failed: could not setup develop branch"
        return 1
    fi

    set_default_branch
    setup_github_labels

    print_success "GitHub repository setup complete"
    return 0
}

# =============================================================================
# Validation Functions
# =============================================================================

check_dependencies() {
    local missing_deps=()

    if ! command -v jq &> /dev/null; then
        missing_deps+=("jq")
    fi

    # awk edits mise.toml and Dockerfile.dev (mise_toml_ensure, OS-package blocks)
    if ! command -v awk &> /dev/null; then
        missing_deps+=("awk")
    fi

    if [[ ${#missing_deps[@]} -gt 0 ]]; then
        print_error "Missing required dependencies: ${missing_deps[*]}"
        print_info "Please install the missing dependencies:"
        print_info "  Ubuntu/Debian: sudo apt-get install ${missing_deps[*]}"
        print_info "  macOS:         brew install ${missing_deps[*]}"
        return 1
    fi

    return 0
}

get_default_project_name() {
    local dir_name
    dir_name=$(basename "$(pwd)")

    if validate_project_name "$dir_name" 2>/dev/null; then
        echo "$dir_name"
    else
        echo ""
    fi
}

# =============================================================================
# Plugin Functions
# =============================================================================

# Load a single plugin and verify it has required functions
load_plugin() {
    local plugin_path="$1"

    # Source the plugin
    if ! source "$plugin_path"; then
        print_error "Failed to load plugin: $plugin_path"
        return 1
    fi

    # Verify required functions exist
    if ! declare -f plugin_name > /dev/null; then
        print_error "Plugin missing required function 'plugin_name': $plugin_path"
        return 1
    fi

    if ! declare -f plugin_description > /dev/null; then
        print_error "Plugin missing required function 'plugin_description': $plugin_path"
        return 1
    fi

    return 0
}

# Load selected plugins in correct order. In add-module mode (#263) we skip
# the plugins that own the shared root assets (core, claude, the optional
# agents, github-actions) — those were already installed during the original
# `setup.sh --monorepo` run, and re-running their plugin_copy hooks would
# overwrite user customizations and language-toolchain marker blocks.
load_selected_plugins() {
    LOADED_PLUGINS=()
    PLUGIN_NAMES=()

    local -a load_order=()
    local skip_root_plugins=false
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        skip_root_plugins=true
    fi

    # 1. Core plugin first (skipped in add-module mode)
    if [[ "$skip_root_plugins" != true ]] && [[ -f "${TEMPLATES_DIR}/core/plugin.sh" ]]; then
        load_order+=("${TEMPLATES_DIR}/core/plugin.sh")
    fi

    # 1.5. Shared agent workflow source (skipped in add-module mode)
    if [[ "$skip_root_plugins" != true ]] && [[ -f "${TEMPLATES_DIR}/agent-workflows/plugin.sh" ]]; then
        load_order+=("${TEMPLATES_DIR}/agent-workflows/plugin.sh")
    fi

    # 2. Selected language plugins
    # node and deno both register PostToolUse format hooks for *.ts/*.tsx
    # (biome vs deno fmt) in the shared .claude/settings.json, so selecting
    # both leaves two competing formatters running on every TypeScript file.
    if [[ " ${SELECTED_LANGUAGES[*]} " == *" node "* ]] && [[ " ${SELECTED_LANGUAGES[*]} " == *" deno "* ]]; then
        print_warning "Both 'node' and 'deno' are selected: their Claude format hooks overlap on *.ts/*.tsx (biome and deno fmt will both run). Consider keeping only one, or remove one hook set from .claude/settings.json afterwards."
    fi
    for lang in "${SELECTED_LANGUAGES[@]}"; do
        local plugin_path="${TEMPLATES_DIR}/languages/${lang}/plugin.sh"
        if [[ -f "$plugin_path" ]]; then
            load_order+=("$plugin_path")
        fi
    done

    # 3. Selected service plugins
    for svc in "${SELECTED_SERVICES[@]}"; do
        local plugin_path="${TEMPLATES_DIR}/services/${svc}/plugin.sh"
        if [[ -f "$plugin_path" ]]; then
            load_order+=("$plugin_path")
        fi
    done

    # 4. Claude plugin (skipped in add-module mode)
    if [[ "$skip_root_plugins" != true ]] && [[ -f "${TEMPLATES_DIR}/claude/plugin.sh" ]]; then
        load_order+=("${TEMPLATES_DIR}/claude/plugin.sh")
    fi

    # 5. Optional agent plugins (#335), in definition order, for every
    #    installed optional agent (codex, agy) — skipped in add-module mode
    if [[ "$skip_root_plugins" != true ]]; then
        local agent_id agent_path
        while IFS= read -r agent_id; do
            [[ " ${AI_INSTALLED_AGENTS[*]} " == *" ${agent_id} "* ]] || continue
            agent_path="${TEMPLATES_DIR}/${agent_id}/plugin.sh"
            if [[ -f "$agent_path" ]]; then
                load_order+=("$agent_path")
            else
                print_warning "$(agent_field "$agent_id" display) plugin not found, skipping"
            fi
        done < <(agent_optional_ids)
    fi

    # 6. GitHub Actions plugins (skipped in add-module mode)
    if [[ "$skip_root_plugins" != true ]] && [[ "$GITHUB_ACTIONS_ENABLED" == true ]]; then
        local github_actions_path="${TEMPLATES_DIR}/github-actions/project-integration/plugin.sh"
        if [[ -f "$github_actions_path" ]]; then
            load_order+=("$github_actions_path")
        else
            print_warning "GitHub Actions project-integration plugin not found, skipping"
        fi
    fi

    # 7. Auto-tag plugin (independent from project-integration; skipped in add-module mode)
    if [[ "$skip_root_plugins" != true ]] && [[ "$AUTO_TAG_ENABLED" == true ]]; then
        local auto_tag_path="${TEMPLATES_DIR}/github-actions/auto-tag/plugin.sh"
        if [[ -f "$auto_tag_path" ]]; then
            load_order+=("$auto_tag_path")
        else
            print_warning "Auto-tag plugin not found, skipping"
        fi
    fi

    if [[ "$skip_root_plugins" == true ]]; then
        print_info "add-module mode: skipping core/claude/codex/github-actions (already installed)"
    fi

    # Load plugins
    for plugin_path in "${load_order[@]}"; do
        if load_plugin "$plugin_path"; then
            local name
            name=$(plugin_name)
            LOADED_PLUGINS+=("$plugin_path")
            PLUGIN_NAMES+=("$name")
            print_success "Loaded plugin: $name - $(plugin_description)"
        else
            print_error "Failed to load: $plugin_path"
            return 1
        fi
    done
}

# Unset plugin functions to prevent carryover between plugins
unset_plugin_functions() {
    unset -f plugin_name plugin_description plugin_copy plugin_post_copy plugin_interactive_setup plugin_dockerfile plugin_post_copy_shared plugin_post_copy_module 2>/dev/null || true
}

# Execute plugin_copy for all loaded plugins
execute_plugin_copies() {
    local target_dir="$1"

    for plugin_path in "${LOADED_PLUGINS[@]}"; do
        # Unset previous plugin functions
        unset_plugin_functions

        # Source plugin
        source "$plugin_path"

        # Execute plugin_copy if it exists
        if declare -f plugin_copy > /dev/null; then
            plugin_copy "$target_dir"
        fi
    done

    unset_plugin_functions
}

# Execute plugin_dockerfile for all loaded plugins
# Inserts OS-package blocks (apt-get) into Dockerfile.dev. Runtimes are not
# installed here: language plugins declare them in mise.toml (#325).
execute_plugin_dockerfiles() {
    local target_dir="$1"
    local dockerfile="${target_dir}/docker/Dockerfile.dev"

    if [[ ! -f "$dockerfile" ]]; then
        print_warning "Dockerfile.dev not found, skipping plugin_dockerfile hooks"
        return
    fi

    # A Dockerfile.dev without the mise runtime layer predates #325: runtimes
    # declared in mise.toml would never be installed into the image.
    if ! grep -qxF '# >>> mise runtimes >>>' "$dockerfile"; then
        print_warning "Dockerfile.dev has no mise runtime layer (created before #325); runtimes in mise.toml will not be installed at build time"
        print_info "See docs/maintenance.md (Migrating a feature-based project) to update docker/Dockerfile.dev"
    fi

    for plugin_path in "${LOADED_PLUGINS[@]}"; do
        # Unset previous plugin functions
        unset_plugin_functions

        # Source plugin
        source "$plugin_path"

        # Execute plugin_dockerfile if it exists
        if declare -f plugin_dockerfile > /dev/null; then
            plugin_dockerfile "$target_dir"
        fi
    done

    unset_plugin_functions
}

# Execute plugin_post_copy for all loaded plugins.
#
# Dispatch (#263):
#   - Single mode (MONOREPO_MODE=false): call plugin_post_copy(root) for every
#     plugin. Identical to pre-#263 behavior.
#   - Monorepo / add-module mode (MONOREPO_MODE=true || IS_ADD_MODULE_MODE=true):
#     for language plugins (path under templates/languages/) that expose
#     plugin_post_copy_module, call plugin_post_copy_shared(root) once and
#     plugin_post_copy_module(root/<module>, <module>) for each module whose
#     language matches this plugin. Non-language plugins (and language plugins
#     missing the new hook) fall back to plugin_post_copy(root).
execute_plugin_post_copies() {
    local target_dir="$1"
    local monorepo_dispatch=false
    if [[ "$MONOREPO_MODE" == true ]] || [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        monorepo_dispatch=true
    fi

    for plugin_path in "${LOADED_PLUGINS[@]}"; do
        # Unset previous plugin functions
        unset_plugin_functions

        # Source plugin
        source "$plugin_path"

        # Execute plugin_interactive_setup FIRST if it exists and we're in interactive mode
        # This ensures variables are set before plugin_post_copy runs
        if declare -f plugin_interactive_setup > /dev/null && check_tty_available; then
            plugin_interactive_setup
        fi

        local is_lang=false
        if [[ "$plugin_path" == */templates/languages/* ]]; then
            is_lang=true
        fi

        if [[ "$monorepo_dispatch" == true ]] && [[ "$is_lang" == true ]] \
            && declare -f plugin_post_copy_module > /dev/null; then

            # Determine this plugin's language id from its parent directory.
            local plugin_lang
            plugin_lang="$(basename "$(dirname "$plugin_path")")"

            # Run shared edits once.
            if declare -f plugin_post_copy_shared > /dev/null; then
                plugin_post_copy_shared "$target_dir"
            fi

            # Run per-module edits for every module that uses this language.
            local entry module_name module_lang
            for entry in "${MODULES[@]}"; do
                module_name="${entry%%:*}"
                module_lang="${entry#*:}"
                if [[ "$module_lang" != "$plugin_lang" ]]; then
                    continue
                fi
                local module_dir="${target_dir}/${module_name}"
                mkdir -p "$module_dir"
                plugin_post_copy_module "$module_dir" "$module_name"
            done
        elif declare -f plugin_post_copy > /dev/null; then
            # Single mode (and non-language / legacy plugins in monorepo mode).
            plugin_post_copy "$target_dir"
        fi
    done

    unset_plugin_functions
}

# =============================================================================
# Language Selection
# =============================================================================

prompt_language_selection() {
    if ! check_tty_available; then
        print_warning "Non-interactive mode: skipping language plugins"
        SELECTED_LANGUAGES=()
        return
    fi

    local lang_count=${#AVAILABLE_LANGUAGES[@]}

    echo "" > /dev/tty
    print_info "Select language templates (comma-separated numbers, or 'all'/'none'):"

    local i=1
    for lang in "${AVAILABLE_LANGUAGES[@]}"; do
        local display_name="${LANGUAGE_DISPLAY_NAMES[$lang]:-$lang}"
        echo "  $i. $display_name" > /dev/tty
        ((i++))
    done

    echo "" > /dev/tty
    echo -n "Enter selection [none]: " > /dev/tty
    local response
    IFS='' read -r response < /dev/tty

    # Build SELECTED_LANGUAGES from input
    SELECTED_LANGUAGES=()

    if [[ -z "$response" ]] || [[ "$response" == "none" ]]; then
        # Empty or 'none' = no languages
        :
    elif [[ "$response" == "all" ]]; then
        SELECTED_LANGUAGES=("${AVAILABLE_LANGUAGES[@]}")
    else
        # Parse comma-separated numbers
        IFS=',' read -ra nums <<< "$response"
        for num in "${nums[@]}"; do
            num=$(echo "$num" | tr -d ' ')
            if [[ "$num" =~ ^[0-9]+$ ]] && [[ "$num" -ge 1 ]] && [[ "$num" -le "$lang_count" ]]; then
                SELECTED_LANGUAGES+=("${AVAILABLE_LANGUAGES[$((num-1))]}")
            else
                print_warning "Invalid selection: $num"
            fi
        done
    fi

    if [[ ${#SELECTED_LANGUAGES[@]} -eq 0 ]]; then
        print_success "Selected: none (skipping language plugins)"
    else
        print_success "Selected: ${SELECTED_LANGUAGES[*]}"
    fi
}

# =============================================================================
# Service Selection
# =============================================================================

prompt_service_selection() {
    if ! check_tty_available; then
        print_warning "Non-interactive mode: skipping service plugins"
        SELECTED_SERVICES=()
        return
    fi

    local svc_count=${#AVAILABLE_SERVICES[@]}

    echo "" > /dev/tty
    print_info "Select service plugins (comma-separated numbers, or 'all'/'none'):"

    local i=1
    for svc in "${AVAILABLE_SERVICES[@]}"; do
        local display_name="${SERVICE_DISPLAY_NAMES[$svc]:-$svc}"
        echo "  $i. $display_name" > /dev/tty
        ((i++))
    done

    echo "" > /dev/tty
    echo -n "Enter selection [none]: " > /dev/tty
    local response
    IFS='' read -r response < /dev/tty

    # Build SELECTED_SERVICES from input
    SELECTED_SERVICES=()

    if [[ -z "$response" ]] || [[ "$response" == "none" ]]; then
        :
    elif [[ "$response" == "all" ]]; then
        SELECTED_SERVICES=("${AVAILABLE_SERVICES[@]}")
    else
        IFS=',' read -ra nums <<< "$response"
        for num in "${nums[@]}"; do
            num=$(echo "$num" | tr -d ' ')
            if [[ "$num" =~ ^[0-9]+$ ]] && [[ "$num" -ge 1 ]] && [[ "$num" -le "$svc_count" ]]; then
                SELECTED_SERVICES+=("${AVAILABLE_SERVICES[$((num-1))]}")
            else
                print_warning "Invalid selection: $num"
            fi
        done
    fi

    # Set feature flags based on selection
    for svc in "${SELECTED_SERVICES[@]}"; do
        case "$svc" in
            postgresql) POSTGRESQL_ENABLED=true ;;
            mysql) MYSQL_ENABLED=true ;;
            redis) REDIS_ENABLED=true ;;
            celery) CELERY_ENABLED=true ;;
        esac
    done

    # Celery requires Python
    if [[ "$CELERY_ENABLED" == true ]]; then
        local python_selected=false
        for lang in "${SELECTED_LANGUAGES[@]}"; do
            if [[ "$lang" == "python" ]]; then
                python_selected=true
                break
            fi
        done

        if [[ "$python_selected" != true ]]; then
            print_warning "Celery requires Python language plugin. Adding Python automatically."
            SELECTED_LANGUAGES+=("python")
        fi

        # Auto-enable Redis if not already selected
        if [[ "$REDIS_ENABLED" != true ]]; then
            print_info "Celery requires Redis. Adding Redis automatically."
            REDIS_ENABLED=true
            SELECTED_SERVICES+=("redis")
        fi
    fi

    # Ensure Redis is loaded before Celery (Celery depends on Redis at setup time)
    if [[ "$CELERY_ENABLED" == true ]] && [[ "$REDIS_ENABLED" == true ]]; then
        local -a reordered=()
        for svc in "${SELECTED_SERVICES[@]}"; do
            [[ "$svc" == "redis" || "$svc" == "celery" ]] && continue
            reordered+=("$svc")
        done
        reordered+=("redis")
        reordered+=("celery")
        SELECTED_SERVICES=("${reordered[@]}")
    fi

    if [[ ${#SELECTED_SERVICES[@]} -eq 0 ]]; then
        print_success "Selected: none (skipping service plugins)"
    else
        print_success "Selected: ${SELECTED_SERVICES[*]}"
    fi
}

# =============================================================================
# Argument Parsing
# =============================================================================

parse_arguments() {
    PROJECT_NAME=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                show_help
                exit 0
                ;;
            -d|--dry-run)
                DRY_RUN=true
                shift
                ;;
            -y|--yes)
                SKIP_CONFIRM=true
                skip_confirm=true
                shift
                ;;
            --lang)
                if [[ -n "${2:-}" ]]; then
                    SELECTED_LANGUAGES+=("$2")
                    shift 2
                else
                    print_error "--lang requires a value"
                    exit 1
                fi
                ;;
            --monorepo)
                MONOREPO_MODE=true
                shift
                ;;
            --module)
                if [[ -z "${2:-}" ]]; then
                    print_error "--module requires a value (format: <name>:<lang> or <name>)"
                    exit 1
                fi
                # Disambiguate the two valid forms (#263 monorepo init takes
                # <name>:<lang>; #265 --upgrade scope filter takes <name>).
                # Both are routed to MODULES here; validate_argument_combinations
                # checks that the form matches the mode.
                if [[ "$2" == *:* ]]; then
                    MODULES+=("$2")
                    MONOREPO_MODE=true
                else
                    UPGRADE_MODULES+=("$2")
                fi
                shift 2
                ;;
            --add-module)
                if [[ -z "${2:-}" ]]; then
                    print_error "--add-module requires a value (module name)"
                    exit 1
                fi
                IS_ADD_MODULE_MODE=true
                ADD_MODULE_NAME="$2"
                shift 2
                ;;
            --primary)
                if [[ -z "${2:-}" ]]; then
                    print_error "--primary requires a value (one of: $(agent_ids_text))"
                    exit 1
                fi
                AI_PRIMARY_REQUESTED="$2"
                shift 2
                ;;
            --reviewer)
                if [[ -z "${2:-}" ]]; then
                    print_error "--reviewer requires a value (one of: $(agent_ids_text "$AGENT_REVIEW_NONE"))"
                    exit 1
                fi
                AI_REVIEW_REQUESTED="$2"
                shift 2
                ;;
            --zed)
                ZED_ENABLED=true
                shift
                ;;
            --ai-profile)
                if [[ -z "${2:-}" ]]; then
                    print_error "--ai-profile requires a value ($(agent_legacy_profiles_text))"
                    exit 1
                fi
                AI_PROFILE="$2"
                AI_PROFILE_SET=true
                shift 2
                ;;
            --postgresql)
                POSTGRESQL_ENABLED=true
                SELECTED_SERVICES+=("postgresql")
                shift
                ;;
            --mysql)
                MYSQL_ENABLED=true
                SELECTED_SERVICES+=("mysql")
                shift
                ;;
            --redis)
                REDIS_ENABLED=true
                SELECTED_SERVICES+=("redis")
                shift
                ;;
            --celery)
                CELERY_ENABLED=true
                # Auto-enable Redis as Celery dependency (Redis must load before Celery)
                if [[ "$REDIS_ENABLED" != true ]]; then
                    REDIS_ENABLED=true
                    SELECTED_SERVICES+=("redis")
                fi
                SELECTED_SERVICES+=("celery")
                shift
                ;;
            --github-actions)
                GITHUB_ACTIONS_ENABLED=true
                shift
                ;;
            --overwrite)
                OVERWRITE_ALL=true
                shift
                ;;
            --create-manifest)
                CREATE_MANIFEST_MODE=true
                shift
                ;;
            --from-version)
                if [[ -z "${2:-}" ]]; then
                    print_error "--from-version requires a value (e.g., v0.0.74 or 'unknown')"
                    exit 1
                fi
                FROM_VERSION="$2"
                shift 2
                ;;
            --refresh)
                REFRESH_MODE=true
                shift
                ;;
            --upgrade)
                UPGRADE_MODE=true
                shift
                ;;
            --target-version)
                if [[ -z "${2:-}" ]]; then
                    print_error "--target-version requires a value (tag, branch, or commit)"
                    exit 1
                fi
                TARGET_VERSION="$2"
                shift 2
                ;;
            --shared-only)
                SHARED_ONLY=true
                shift
                ;;
            --prune)
                PRUNE_ENABLED=true
                shift
                ;;
            --force)
                FORCE=true
                shift
                ;;
            -*)
                # --<id> installs an optional agent from the agent definition
                # (#335; --codex, --agy). It never assigns a role by itself.
                if [[ "$1" == --* ]] && agent_is_known "${1#--}" &&
                    [[ "$(agent_field "${1#--}" install)" == "optional" ]]; then
                    AI_INSTALL_REQUESTED+=("${1#--}")
                    shift
                    continue
                fi
                print_error "Unknown option: $1"
                echo "Use --help for usage information"
                exit 1
                ;;
            *)
                if [[ -z "$PROJECT_NAME" ]]; then
                    PROJECT_NAME="$1"
                else
                    print_error "Unexpected argument: $1"
                    exit 1
                fi
                shift
                ;;
        esac
    done

    validate_argument_combinations
}

# Reject mutually-exclusive flag combinations and other invalid mixes
# (#263, #265). Documented in docs/design/shared/api-spec.md ::
# Setup / Plugin Surface.
validate_argument_combinations() {
    # Agent selection (#335): unknown ids, a same-agent primary/reviewer and
    # contradictions with --ai-profile are reported before any prompt.
    resolve_cli_agent_selection > /dev/null

    if [[ "$REFRESH_MODE" == true ]]; then
        if [[ "$CREATE_MANIFEST_MODE" == true || "$UPGRADE_MODE" == true || "$IS_ADD_MODULE_MODE" == true ]] || scaffold_flags_supplied ||
            [[ -n "$FROM_VERSION" || -n "$TARGET_VERSION" || "$SHARED_ONLY" == true || "$PRUNE_ENABLED" == true || "$FORCE" == true || ${#UPGRADE_MODULES[@]} -gt 0 ]]; then
            print_error "--refresh accepts only --dry-run and --yes; scaffold and upgrade options are separate modes"
            exit 1
        fi
        return 0
    fi

    if [[ "$CREATE_MANIFEST_MODE" == true || "$UPGRADE_MODE" == true ]] && [[ "$OVERWRITE_ALL" == true || -n "$PROJECT_NAME" ]]; then
        print_error "Maintenance operates on the current directory; --overwrite and PROJECT_NAME are scaffold-only"
        exit 1
    fi

    # Manifest modes (#265) are mutually exclusive with each other.
    if [[ "$CREATE_MANIFEST_MODE" == true ]] && [[ "$UPGRADE_MODE" == true ]]; then
        print_error "--create-manifest and --upgrade are mutually exclusive"
        exit 1
    fi

    # --create-manifest is exclusive with every scaffold/upgrade flag (#265).
    if [[ "$CREATE_MANIFEST_MODE" == true ]]; then
        if [[ "$MONOREPO_MODE" == true ]]; then
            print_error "--create-manifest is mutually exclusive with --monorepo / --module"
            exit 1
        fi
        if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
            print_error "--create-manifest is mutually exclusive with --add-module"
            exit 1
        fi
        if [[ ${#UPGRADE_MODULES[@]} -gt 0 ]]; then
            print_error "--create-manifest is mutually exclusive with --module <name>"
            exit 1
        fi
        if [[ ${#SELECTED_LANGUAGES[@]} -gt 0 ]]; then
            print_error "--create-manifest does not accept --lang (no scaffold work is done)"
            exit 1
        fi
        if [[ ${#SELECTED_SERVICES[@]} -gt 0 ]]; then
            print_error "--create-manifest does not accept service flags (--postgresql, --mysql, --redis, --celery)"
            exit 1
        fi
        if [[ "$GITHUB_ACTIONS_ENABLED" == true ]]; then
            print_error "--create-manifest does not accept feature flags (--github-actions)"
            exit 1
        fi
        if agent_selection_supplied; then
            print_error "--create-manifest does not accept agent selection (--primary, --reviewer, --ai-profile, agent install flags); no scaffold work is done"
            exit 1
        fi
        if [[ "$SHARED_ONLY" == true ]] || [[ "$PRUNE_ENABLED" == true ]] || [[ "$FORCE" == true ]] || [[ -n "$TARGET_VERSION" ]]; then
            print_error "--shared-only / --prune / --force / --target-version are upgrade-only flags"
            exit 1
        fi
        return 0
    fi

    # --upgrade is exclusive with the scaffold modes (#265).
    if [[ "$UPGRADE_MODE" == true ]]; then
        # Order matters: check --module <n>:<l> before the generic
        # --monorepo check, because the parser sets MONOREPO_MODE=true
        # whenever --module foo:bar is seen.
        if [[ ${#MODULES[@]} -gt 0 ]]; then
            print_error "--upgrade does not accept --module <name>:<lang>; use --module <name> instead"
            exit 1
        fi
        if [[ "$MONOREPO_MODE" == true ]]; then
            print_error "--upgrade is mutually exclusive with --monorepo"
            exit 1
        fi
        if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
            print_error "--upgrade is mutually exclusive with --add-module"
            exit 1
        fi
        if [[ ${#SELECTED_LANGUAGES[@]} -gt 0 ]]; then
            print_error "--upgrade does not accept --lang (the manifest records languages)"
            exit 1
        fi
        if [[ ${#SELECTED_SERVICES[@]} -gt 0 ]]; then
            print_error "--upgrade does not accept service flags"
            exit 1
        fi
        if [[ "$GITHUB_ACTIONS_ENABLED" == true ]] || [[ "$AUTO_TAG_ENABLED" == true ]]; then
            print_error "--upgrade does not accept feature flags (--github-actions, --auto-tag)"
            exit 1
        fi
        if agent_selection_supplied; then
            print_error "--upgrade does not accept agent selection (--primary, --reviewer, --ai-profile, agent install flags); the manifest records it"
            exit 1
        fi
        if [[ -n "$FROM_VERSION" ]]; then
            print_error "--from-version is only valid with --create-manifest"
            exit 1
        fi
        return 0
    fi

    # --from-version is only meaningful with --create-manifest.
    if [[ -n "$FROM_VERSION" ]]; then
        print_error "--from-version is only valid with --create-manifest"
        exit 1
    fi

    # --target-version / --shared-only / --prune / --force / --module <name>
    # are upgrade-only.
    if [[ -n "$TARGET_VERSION" ]] || [[ "$SHARED_ONLY" == true ]] || [[ "$PRUNE_ENABLED" == true ]] || [[ "$FORCE" == true ]]; then
        print_error "--target-version / --shared-only / --prune / --force are only valid with --upgrade"
        exit 1
    fi
    if [[ ${#UPGRADE_MODULES[@]} -gt 0 ]]; then
        print_error "--module <name> (no :lang) is only valid with --upgrade; use --module <name>:<lang> for monorepo init"
        exit 1
    fi

    # --add-module is exclusive with monorepo init flags
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        if [[ "$MONOREPO_MODE" == true ]] && [[ ${#MODULES[@]} -gt 0 ]]; then
            print_error "--module cannot be combined with --add-module (--module is init-only)"
            exit 1
        fi
        if [[ ${#MODULES[@]} -gt 0 ]]; then
            print_error "--module cannot be combined with --add-module"
            exit 1
        fi
        # --add-module via CLI requires --lang to specify the new module's language
        if [[ ${#SELECTED_LANGUAGES[@]} -gt 0 ]]; then
            ADD_MODULE_LANG="${SELECTED_LANGUAGES[0]}"
            if [[ ${#SELECTED_LANGUAGES[@]} -gt 1 ]]; then
                print_error "--add-module accepts a single --lang (got ${#SELECTED_LANGUAGES[@]})"
                exit 1
            fi
            if ! validate_language "$ADD_MODULE_LANG"; then
                exit 1
            fi
        fi
        # --monorepo + --add-module (without --module) is also rejected as a redundant
        # signal — --add-module already implies "operate on an existing monorepo".
        if [[ "$MONOREPO_MODE" == true ]]; then
            print_error "--monorepo and --add-module are mutually exclusive"
            exit 1
        fi
        return 0
    fi

    # In monorepo init mode, --lang at the root level is invalid; languages
    # come from --module entries.
    if [[ "$MONOREPO_MODE" == true ]] && [[ ${#SELECTED_LANGUAGES[@]} -gt 0 ]]; then
        print_error "--lang is not allowed in monorepo mode; use --module <name>:<lang> instead"
        exit 1
    fi

    # Validate languages embedded in --module entries.
    local entry name lang
    for entry in "${MODULES[@]}"; do
        name="${entry%%:*}"
        lang="${entry#*:}"
        if ! validate_module_name "$name"; then
            exit 1
        fi
        if ! validate_language "$lang"; then
            exit 1
        fi
    done
}

# Verify a language id is one of AVAILABLE_LANGUAGES.
# Usage: validate_language <lang>
validate_language() {
    local lang="$1"
    local available
    for available in "${AVAILABLE_LANGUAGES[@]}"; do
        if [[ "$available" == "$lang" ]]; then
            return 0
        fi
    done
    print_error "Unknown language '$lang' (available: ${AVAILABLE_LANGUAGES[*]})"
    return 1
}

# =============================================================================
# AI Profile Functions
# =============================================================================

# Apply a selection JSON (scripts/lib/agents.sh) to every resolved global:
# the identifier globals and their legacy projections (AI_PROFILE,
# CODEX_ENABLED and the display strings). This is the only writer of those
# globals, so the summary, banner, plugin loading, placeholder rendering and
# manifest inference all see one consistent selection.
#
# Usage: apply_agent_selection <selection_json>
apply_agent_selection() {
    local selection="$1" fields
    fields=$(jq -r '[.primary, .review, .ai_profile, (.codex_enabled | tostring),
        .primary_display, .review_display, (.installed | join(" "))] | @tsv' \
        <<< "$selection") || return 1
    local installed
    IFS=$'\t' read -r AI_PRIMARY_ID AI_REVIEW_ID AI_PROFILE CODEX_ENABLED \
        AI_PRIMARY_AGENT AI_REVIEW_AGENT installed <<< "$fields"
    read -r -a AI_INSTALLED_AGENTS <<< "$installed"
}

# Re-derive the selection of an existing project (design #335 §Data Flow 3).
# Sources, first valid wins, each evaluated as one object (identifier keys
# together with that object's ai_profile):
#   1. <options_json> (manifest scaffold_options) when it has identifier keys
#   2. <target_dir>/.tarnished/agent-profile.json when it has rendered ids
#   3. the legacy keys: ai_profile from the options, else the profile, else
#      claude-main; codex_enabled from the options, else .codex/config.toml
# Prints the selection JSON. Warnings go to stderr (callers capture stdout).
#
# Usage: agent_selection_for_target <target_dir> [<options_json>]
agent_selection_for_target() {
    local target_dir="$1" options_json="${2:-}"
    [[ -n "$options_json" ]] || options_json='{}'
    local profile_file="${target_dir}/.tarnished/agent-profile.json"
    local profile='{}'
    if [[ -f "$profile_file" ]] && jq -e 'type == "object"' "$profile_file" >/dev/null 2>&1; then
        profile=$(jq -c . "$profile_file")
    fi
    local codex_evidence=false
    [[ -f "${target_dir}/.codex/config.toml" ]] && codex_evidence=true

    local selection
    if [[ "$(agent_options_id_shape "$options_json")" != absent ]]; then
        if selection=$(agent_selection_from_options "$options_json" "$codex_evidence" 2>/dev/null); then
            printf '%s\n' "$selection"
            return 0
        fi
        print_warning "manifest agent identifier keys invalid or inconsistent with ai_profile; using legacy fields" >&2
    elif [[ "$(agent_options_id_shape "$profile")" != absent ]]; then
        if selection=$(agent_selection_from_options "$profile" "$codex_evidence" 2>/dev/null); then
            printf '%s\n' "$selection"
            return 0
        fi
        print_warning "agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields" >&2
    fi

    local ai_profile codex_enabled
    ai_profile=$(jq -rn --argjson o "$options_json" --argjson p "$profile" '
        [$o.ai_profile, $p.ai_profile] | map(strings) | first // "claude-main"')
    codex_enabled=$(jq -rn --argjson o "$options_json" --arg e "$codex_evidence" '
        if ($o.codex_enabled | type) == "boolean" then $o.codex_enabled else $e end')
    agent_selection_from_legacy "$ai_profile" "$codex_enabled"
}

# True when any agent selection option was given on the command line
# (--primary, --reviewer, --ai-profile, or an agent install flag).
agent_selection_supplied() {
    [[ -n "$AI_PRIMARY_REQUESTED" || -n "$AI_REVIEW_REQUESTED" ||
        "$AI_PROFILE_SET" == true || ${#AI_INSTALL_REQUESTED[@]} -gt 0 ]]
}

# Resolve the raw CLI (or prompt) inputs into a selection JSON on stdout.
# Exits 1 with the resolver's error message on invalid or contradictory
# input, so callers in a command substitution must add `|| exit 1`.
#
# Usage: resolve_cli_agent_selection
resolve_cli_agent_selection() {
    local -a args=()
    local id
    [[ -z "$AI_PRIMARY_REQUESTED" ]] || args+=(--primary "$AI_PRIMARY_REQUESTED")
    [[ -z "$AI_REVIEW_REQUESTED" ]] || args+=(--reviewer "$AI_REVIEW_REQUESTED")
    [[ "$AI_PROFILE_SET" != true ]] || args+=(--ai-profile "$AI_PROFILE")
    for id in "${AI_INSTALL_REQUESTED[@]}"; do
        args+=(--install "$id")
    done
    agent_selection_resolve "${args[@]}" || exit 1
}

# Prompt I/O, split out so tests can drive the menus without a terminal.
_agent_prompt_say() { echo "$@" > /dev/tty; }
_agent_prompt_read() { local line; IFS='' read -r line < /dev/tty; printf '%s' "$line"; }

# Interactive primary-then-reviewer selection built from the agent
# definition (#335, replaces the fixed four-item profile menu). Runs only on
# a TTY when no agent role option (--ai-profile, --primary, --reviewer) was
# given; install flags only seed the reviewer default. Pressing Enter twice
# keeps today's default (Claude Code primary, no external reviewer; with
# --codex, Codex CLI reviews). The legacy dual profile is reachable through
# --ai-profile dual only. Sets AI_PRIMARY_REQUESTED / AI_REVIEW_REQUESTED.
prompt_agent_selection() {
    if ! check_tty_available || [[ "$AI_PROFILE_SET" == true ]] ||
        [[ -n "$AI_PRIMARY_REQUESTED" || -n "$AI_REVIEW_REQUESTED" ]]; then
        return 0
    fi

    local -a ids=()
    local id
    while IFS= read -r id; do
        ids+=("$id")
    done < <(agent_ids)

    _agent_prompt_say ""
    print_info "Select primary agent:"
    local i
    for i in "${!ids[@]}"; do
        local marker=""
        [[ "$i" -eq 0 ]] && marker=" (default)"
        _agent_prompt_say "  $((i + 1)). $(agent_field "${ids[$i]}" display)${marker}"
    done
    _agent_prompt_say -n "Enter selection [1]: "
    local response primary="${ids[0]}"
    response="$(_agent_prompt_read)"
    if [[ -n "$response" ]]; then
        if [[ "$response" =~ ^[0-9]+$ ]] && (( response >= 1 && response <= ${#ids[@]} )); then
            primary="${ids[$((response - 1))]}"
        else
            print_warning "Invalid primary agent selection '$response'; using $(agent_field "$primary" display)"
        fi
    fi

    # Default reviewer over {always agents} + install flags + primary.
    local -a seed=(--primary "$primary")
    for id in "${AI_INSTALL_REQUESTED[@]}"; do
        seed+=(--install "$id")
    done
    local default_review
    default_review=$(agent_selection_resolve "${seed[@]}" | jq -r .review) || exit 1

    local -a choices=("$AGENT_REVIEW_NONE")
    for id in "${ids[@]}"; do
        [[ "$id" == "$primary" ]] || choices+=("$id")
    done
    local default_index=1
    _agent_prompt_say ""
    print_info "Select external reviewer:"
    for i in "${!choices[@]}"; do
        local label="None (no configured reviewer)" marker=""
        [[ "${choices[$i]}" == "$AGENT_REVIEW_NONE" ]] ||
            label="$(agent_field "${choices[$i]}" display)"
        if [[ "${choices[$i]}" == "$default_review" ]]; then
            marker=" (default)"
            default_index=$((i + 1))
        fi
        _agent_prompt_say "  $((i + 1)). ${label}${marker}"
    done
    _agent_prompt_say -n "Enter selection [${default_index}]: "
    local reviewer="$default_review"
    response="$(_agent_prompt_read)"
    if [[ -n "$response" ]]; then
        if [[ "$response" =~ ^[0-9]+$ ]] && (( response >= 1 && response <= ${#choices[@]} )); then
            reviewer="${choices[$((response - 1))]}"
        else
            print_warning "Invalid reviewer selection '$response'; using the default"
        fi
    fi

    AI_PRIMARY_REQUESTED="$primary"
    AI_REVIEW_REQUESTED="$reviewer"
}

# =============================================================================
# Mode Resolution (#263)
# =============================================================================

# Resolve the operating mode based on flags, the pre-existing state of the
# CWD, and (when interactive) user choice. After this returns, exactly one
# of three states holds:
#
#   1. Single mode:    MONOREPO_MODE=false, IS_ADD_MODULE_MODE=false
#   2. Monorepo init:  MONOREPO_MODE=true,  IS_ADD_MODULE_MODE=false, MODULES non-empty
#   3. Add-module:     IS_ADD_MODULE_MODE=true, MODULES has exactly 1 entry
#
# In modes 2 and 3, SELECTED_LANGUAGES is populated from MODULES so the
# downstream language-selection prompt is skipped.
resolve_setup_mode() {
    local target_dir
    target_dir="$(pwd)"

    # --- Add-module path ------------------------------------------------------
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        if ! detect_existing_monorepo "$target_dir"; then
            print_error "No modules.json found in $target_dir. Run with --monorepo first."
            exit 1
        fi

        # Validate the registry NOW, before any plugin writes — fail fast
        # on malformed JSON or unsupported `version` (Critical #2 from
        # the #263 review).
        if ! read_modules_json "$target_dir" >/dev/null; then
            exit 1
        fi

        # Anchor PROJECT_NAME to the existing monorepo so the new module's
        # generated content (CLAUDE.md, service compose substitution, etc.)
        # matches what was written by the original --monorepo init — even
        # if the user typed a different name or renamed the directory
        # (Warning #4 from #263 review).
        local canonical
        if canonical=$(derive_project_name_from_compose "$target_dir"); then
            if [[ "$PROJECT_NAME" != "$canonical" ]]; then
                print_info "Using existing project name '$canonical' (overrides '$PROJECT_NAME')"
                PROJECT_NAME="$canonical"
            fi
        fi

        # Module name validated already; need the language too.
        if [[ -z "$ADD_MODULE_LANG" ]]; then
            if check_tty_available; then
                # Interactive completion of a partial CLI invocation.
                local lang
                while true; do
                    echo -n "Module language for '$ADD_MODULE_NAME' (${AVAILABLE_LANGUAGES[*]}): " > /dev/tty
                    IFS='' read -r lang < /dev/tty
                    if validate_language "$lang"; then
                        ADD_MODULE_LANG="$lang"
                        break
                    fi
                done
            else
                print_error "--add-module requires --lang in non-interactive mode"
                exit 1
            fi
        fi

        if ! validate_module_name "$ADD_MODULE_NAME"; then
            exit 1
        fi

        MODULES=("${ADD_MODULE_NAME}:${ADD_MODULE_LANG}")
        SELECTED_LANGUAGES=("$ADD_MODULE_LANG")
        print_info "Add-module mode: ${ADD_MODULE_NAME} (${ADD_MODULE_LANG})"
        return 0
    fi

    # --- Auto-detect existing monorepo (no explicit flag) ---------------------
    # If the user just ran `./setup.sh` in a directory that already contains
    # modules.json, offer to add a module rather than re-init from scratch.
    if [[ "$MONOREPO_MODE" != true ]] && detect_existing_monorepo "$target_dir"; then
        # Validate before offering anything (Critical #2 from #263 review).
        if ! read_modules_json "$target_dir" >/dev/null; then
            exit 1
        fi
        if check_tty_available; then
            echo "" > /dev/tty
            print_info "Existing monorepo detected (modules.json present)."
            if confirm "Add a new module?" "y"; then
                IS_ADD_MODULE_MODE=true
                local entry name lang
                entry=$(prompt_add_module)
                name="${entry%%:*}"
                lang="${entry#*:}"
                ADD_MODULE_NAME="$name"
                ADD_MODULE_LANG="$lang"
                MODULES=("$entry")
                SELECTED_LANGUAGES=("$lang")
                print_info "Add-module mode: ${name} (${lang})"
                return 0
            fi
            # User declined; nothing to do.
            print_info "Nothing to do."
            exit 0
        else
            # Non-interactive run inside an existing monorepo with no flags
            # is a no-op (avoid accidental re-init in CI).
            print_info "Existing monorepo detected; no flags given. Use --add-module to add."
            exit 0
        fi
    fi

    # --- Monorepo init path ---------------------------------------------------
    if [[ "$MONOREPO_MODE" == true ]]; then
        if [[ ${#MODULES[@]} -eq 0 ]]; then
            if check_tty_available; then
                prompt_module_loop
            else
                print_error "--monorepo requires --module entries in non-interactive mode"
                exit 1
            fi
        fi
        derive_selected_languages_from_modules
        return 0
    fi

    # --- Default: ask whether to enable monorepo (interactive only) ----------
    if check_tty_available; then
        local answer
        answer=$(prompt_monorepo_mode)
        if [[ "$answer" == "true" ]]; then
            MONOREPO_MODE=true
            prompt_module_loop
            derive_selected_languages_from_modules
            return 0
        fi
    fi

    # Fall through: single mode (no change).
}

# Populate SELECTED_LANGUAGES from MODULES (deduplicated, order-preserving).
derive_selected_languages_from_modules() {
    local seen entry lang
    declare -A seen=()
    SELECTED_LANGUAGES=()
    for entry in "${MODULES[@]}"; do
        lang="${entry#*:}"
        if [[ -z "${seen[$lang]:-}" ]]; then
            SELECTED_LANGUAGES+=("$lang")
            seen[$lang]=1
        fi
    done
}

# In add-module mode, fail fast (or prompt) when the requested module name
# already exists in modules.json. Honors --overwrite (-y also bypasses the
# prompt). Exits 0 on a clean decline.
check_add_module_conflict() {
    local target_dir entry name
    target_dir="$(pwd)"

    for entry in "${MODULES[@]}"; do
        name="${entry%%:*}"
        if ! find_module_by_name "$target_dir" "$name"; then
            continue
        fi

        if [[ "$OVERWRITE_ALL" == true ]]; then
            print_warning "Module '$name' exists; will overwrite (--overwrite)"
            continue
        fi

        if check_tty_available; then
            if confirm "Module '$name' already exists. Overwrite?" "n"; then
                OVERWRITE_ALL=true
                print_info "Overwriting module '$name' on user confirmation"
            else
                print_info "Skipped: $name"
                exit 0
            fi
        else
            print_error "Module '$name' exists. Re-run with --overwrite to replace."
            exit 1
        fi
    done
}

# Reduce both the interactive AVAILABLE_SERVICES list and the CLI-flag-set
# SELECTED_SERVICES list to only those services that would NOT collide with
# something already defined in the existing docker-compose.yml (FR-10,
# Critical #3 from #263 review).
#
# We compute "would collide" by reading the candidate overlay's own service
# keys and substituting {{PROJECT_NAME}}, then checking against the target's
# current top-level service list. This is more accurate than hardcoded
# suffix tables — postgresql and mysql both produce `<project>-db`, celery
# produces both `-celery-worker` and `-celery-beat`, etc.
filter_available_services_for_add_module() {
    local target_dir svc_id
    target_dir="$(pwd)"

    if [[ ! -f "${target_dir}/docker-compose.yml" ]]; then
        return 0
    fi

    # Filter interactive offer list.
    local -a remaining=()
    for svc_id in "${AVAILABLE_SERVICES[@]}"; do
        if service_overlay_collides_with_target "$svc_id" "$target_dir"; then
            print_info "Service '$svc_id' would collide with existing compose service; will not offer."
        else
            remaining+=("$svc_id")
        fi
    done
    AVAILABLE_SERVICES=("${remaining[@]}")

    # Scrub the CLI-flag-populated SELECTED_SERVICES list too — without this,
    # `--add-module foo --lang python --postgresql` against a project that
    # already has postgres would re-run the postgres plugin and append
    # duplicate compose services / depends_on / env vars.
    local -a selected_remaining=()
    for svc_id in "${SELECTED_SERVICES[@]}"; do
        if service_overlay_collides_with_target "$svc_id" "$target_dir"; then
            print_warning "Service '$svc_id' (from CLI flag) would collide with existing compose service; skipping."
        else
            selected_remaining+=("$svc_id")
        fi
    done
    SELECTED_SERVICES=("${selected_remaining[@]}")
}

# Check whether the candidate service plugin's compose overlay would
# introduce a service key that already exists in the target compose file.
# Returns 0 (collision) / 1 (no collision).
service_overlay_collides_with_target() {
    local svc_id="$1"
    local target_dir="$2"
    local overlay="${TEMPLATES_DIR}/services/${svc_id}/docker-compose.${svc_id}.yml"

    [[ -f "$overlay" ]] || return 1

    local existing_services overlay_services
    existing_services=$(list_existing_compose_services "$target_dir")

    # Substitute {{PROJECT_NAME}} FIRST so the resulting service keys match
    # the same `^  [a-zA-Z]...` shape as list_existing_compose_services
    # (raw overlay keys start with `{`, so awk needs the substituted form).
    overlay_services=$(sed "s|{{PROJECT_NAME}}|${PROJECT_NAME}|g" "$overlay" | awk '
        /^services:[[:space:]]*$/ { in_services = 1; next }
        /^[a-zA-Z]/ && !/^[[:space:]]/ { in_services = 0 }
        in_services && /^  [a-zA-Z][a-zA-Z0-9_-]*:[[:space:]]*$/ {
            sub(/^  /, ""); sub(/:[[:space:]]*$/, ""); print
        }
    ')

    local svc existing
    for svc in $overlay_services; do
        for existing in $existing_services; do
            if [[ "$svc" == "$existing" ]]; then
                return 0
            fi
        done
    done
    return 1
}

# =============================================================================
# Manifest Modes (#265)
# =============================================================================

# Infer the scaffold_options object as a JSON string from filesystem evidence
# in <target_dir>. Used by --create-manifest to fill the manifest's
# scaffold_options field for legacy projects that have no recorded scaffold
# parameters.
#
# Usage: infer_scaffold_options <target_dir> <monorepo_bool> [<single_lang>]
#   <single_lang> overrides languages[] when set (used by per-module
#   manifests where the module's language is known from modules.json).
infer_scaffold_options() {
    local target_dir="$1"
    local monorepo_flag="$2"
    local single_lang="${3:-}"

    local languages_json='[]'
    if [[ -n "$single_lang" ]]; then
        languages_json=$(printf '%s' "$single_lang" | jq -Rs 'split("\n") | map(select(length>0))')
    elif [[ "$monorepo_flag" == true ]] && [[ -f "$target_dir/modules.json" ]]; then
        languages_json=$(jq '[.modules[].language] | unique' "$target_dir/modules.json" 2>/dev/null || echo '[]')
    else
        # Single mode: probe for the per-language marker files emitted by
        # each language plugin's plugin_post_copy.
        local langs=()
        [[ -f "$target_dir/Cargo.toml" ]] && langs+=(rust)
        [[ -f "$target_dir/pyproject.toml" ]] && langs+=(python)
        [[ -f "$target_dir/package.json" ]] && langs+=(node)
        [[ -f "$target_dir/deno.json" || -f "$target_dir/deno.jsonc" ]] && langs+=(deno)
        [[ -f "$target_dir/go.mod" ]] && langs+=(go)
        # LaTeX has no canonical root manifest; the build-pdf workflow is
        # the cleanest indicator.
        [[ -f "$target_dir/.github/workflows/build-pdf.yml" ]] && langs+=(latex)
        # Godot is tooling-only (no project.godot yet), so probe the files the
        # plugin emits; the upgrade staging run then rebuilds the same tree.
        [[ -f "$target_dir/gdlintrc" || -f "$target_dir/.github/workflows/godot-quality-check.yml" ]] && langs+=(godot)
        if [[ ${#langs[@]} -eq 0 ]]; then
            languages_json='[]'
        else
            languages_json=$(printf '%s\n' "${langs[@]}" | jq -Rs 'split("\n") | map(select(length>0))')
        fi
    fi

    # Services: scan docker-compose.yml for top-level service ids that match
    # the well-known plugin names. Per-module manifests do not carry services
    # (services are project-wide).
    local services_json='[]'
    if [[ -z "$single_lang" ]] && [[ -f "$target_dir/docker-compose.yml" ]]; then
        local svcs=()
        # Service names use the {{PROJECT_NAME}}-<svc> convention; check for
        # the `<...>-db|redis|celery-worker` shapes.
        local compose="$target_dir/docker-compose.yml"
        grep -qE '^  [a-z][a-z0-9_-]*-db:[[:space:]]*$' "$compose" 2>/dev/null && {
            # disambiguate db type by the image
            if grep -q "image: postgres" "$compose"; then svcs+=(postgresql); fi
            if grep -q "image: mysql" "$compose"; then svcs+=(mysql); fi
        }
        grep -qE '^  [a-z][a-z0-9_-]*-redis:[[:space:]]*$' "$compose" 2>/dev/null && svcs+=(redis)
        grep -qE '^  [a-z][a-z0-9_-]*-celery-worker:[[:space:]]*$' "$compose" 2>/dev/null && svcs+=(celery)
        if [[ ${#svcs[@]} -gt 0 ]]; then
            services_json=$(printf '%s\n' "${svcs[@]}" | jq -Rs 'split("\n") | map(select(length>0))')
        fi
    fi

    local gha=false ata=false codex=false zed=false ai_profile="claude-main"
    [[ -f "$target_dir/.github/workflows/project-integration.yml" ]] && gha=true
    [[ -f "$target_dir/.github/workflows/auto-tag.yml" ]] && ata=true
    [[ -f "$target_dir/.codex/config.toml" ]] && codex=true
    [[ -f "$target_dir/.zed/settings.json" ]] && zed=true
    if [[ -f "$target_dir/.tarnished/agent-profile.json" ]]; then
        ai_profile=$(jq -r '.ai_profile // "claude-main"' "$target_dir/.tarnished/agent-profile.json" 2>/dev/null || echo "claude-main")
    fi

    # Agent identifier keys (#335) are a root concern: module-scope options
    # (single_lang set) omit them. They come from the profile when its keys
    # are valid and consistent, otherwise from the legacy mapping of the
    # emitted ai_profile, so the emitted keys never contradict each other.
    local agent_keys_json='{}'
    if [[ -z "$single_lang" ]]; then
        local profile_json='{}' selection=""
        if [[ -f "$target_dir/.tarnished/agent-profile.json" ]] &&
            jq -e 'type == "object"' "$target_dir/.tarnished/agent-profile.json" >/dev/null 2>&1; then
            profile_json=$(jq -c . "$target_dir/.tarnished/agent-profile.json")
        fi
        if ! selection=$(agent_selection_from_options "$profile_json" "$codex" 2>/dev/null) ||
            [[ "$(jq -r .ai_profile <<< "$selection")" != "$ai_profile" ]]; then
            if [[ "$(agent_options_id_shape "$profile_json")" != absent ]]; then
                print_warning "agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields" >&2
            fi
            selection=$(agent_selection_from_legacy "$ai_profile" "$codex")
        fi
        agent_keys_json=$(jq -c '{primary_agent_id: .primary, review_agent_id: .review,
            installed_agents: .installed}' <<< "$selection")
    fi

    jq -n \
        --argjson agent_keys "$agent_keys_json" \
        --argjson languages "$languages_json" \
        --argjson services "$services_json" \
        --arg ai_profile "$ai_profile" \
        --argjson gha "$gha" \
        --argjson ata "$ata" \
        --argjson codex "$codex" \
        --argjson zed "$zed" \
        --argjson monorepo "$monorepo_flag" \
        '{
            languages: $languages,
            services: $services,
            github_actions_enabled: $gha,
            auto_tag_enabled: $ata,
            ai_profile: $ai_profile,
            codex_enabled: $codex,
            zed_enabled: $zed,
            monorepo: $monorepo
        } + $agent_keys'
}

# Explicit initial-scaffold selections cannot be used to re-scaffold a project.
scaffold_flags_supplied() {
    [[ -n "$PROJECT_NAME" || "$MONOREPO_MODE" == true || ${#MODULES[@]} -gt 0 ||
        ${#SELECTED_LANGUAGES[@]} -gt 0 || ${#SELECTED_SERVICES[@]} -gt 0 ||
        "$ZED_ENABLED" == true || "$GITHUB_ACTIONS_ENABLED" == true ||
        "$AUTO_TAG_ENABLED" == true || "$OVERWRITE_ALL" == true ]] || agent_selection_supplied
}

existing_tarnished_project() {
    local root="$1" marker
    for marker in .tarnished-manifest.json .tarnished/refresh.json .tarnished/agent-profile.json modules.json; do
        [[ -e "$root/$marker" || -L "$root/$marker" ]] && return 0
    done
    return 1
}

validate_maintenance_target() {
    local root="$1" marker
    for marker in .tarnished-manifest.json .tarnished/refresh.json .tarnished/agent-profile.json modules.json; do
        if ! manifest_safe_path "$root" "$marker"; then
            print_error "Unsafe project marker: $root/$marker; replace symlink or directory with an ordinary project file before maintenance"
            return 1
        fi
        if [[ -f "$root/$marker" ]] && ! jq -e 'type == "object"' "$root/$marker" >/dev/null 2>&1; then
            print_error "Malformed project marker: $root/$marker; repair it before maintenance"
            return 1
        fi
    done
    if [[ -f "$root/modules.json" ]]; then
        if ! jq -e '.version == 1 and (.modules | type == "array") and all(.modules[]; (.name | type == "string") and (.language | type == "string"))' "$root/modules.json" >/dev/null; then
            print_error "Invalid modules.json; repair the module registry before maintenance"
            return 1
        fi
        local module lang
        while IFS=$'\t' read -r module lang; do
            if ! validate_module_name "$module" || ! validate_language "$lang" ||
                ! manifest_safe_path "$root" "$module/.tarnished-manifest.json"; then
                print_error "Unsafe module scope: $module"
                return 1
            fi
        done < <(jq -r '.modules[] | [.name, .language] | @tsv' "$root/modules.json")
    fi
}

# Use this checkout's safe updater, even when the installed helper is legacy.
run_refresh() {
    local root="$1" source="${2:-$SCRIPT_DIR}"
    root=$(manifest_physical_root "$root") || { print_error "Unsafe project root; use an ordinary project directory"; return 1; }
    # Reject a self-hosted or nested source before config migration and helper
    # installation. Runtime's nonfatal rejection cannot guard subsequent setup writes.
    if [[ "$root" == "$SCRIPT_DIR" || "$root" == "$SCRIPT_DIR/"* || "$SCRIPT_DIR" == "$root/"* ]]; then
        print_error "Refresh source/target overlap: $SCRIPT_DIR and $root; invoke a separate Tarnished checkout from the downstream project"
        return 1
    fi
    source=$(manifest_physical_root "$source") || return 1
    if [[ ! -d "$source" || "$root" == "$source" || "$root" == "$source/"* || "$source" == "$root/"* ]]; then
        print_error "Refresh source/target overlap or unavailable source: $source"
        return 1
    fi
    validate_maintenance_target "$root" || return 1
    local old_manifest='{}'
    if manifest_exists "$root"; then
        old_manifest=$(manifest_read "$root") || return 1
    fi
    local default_catalog="$source/templates/agent-workflows/.tarnished/refresh.json"
    local legacy="$SCRIPT_DIR/scripts/lib/refresh-legacy.json"
    local config="$root/.tarnished/refresh.json" candidate temp_config="" config_start_hash=""
    [[ ! -f "$config" ]] || config_start_hash=$(sha256_file "$config") || return 1
    local updater="$SCRIPT_DIR/templates/core/.devcontainer/scripts/refresh-assets.sh"
    if [[ ! -f "$config" ]]; then
        candidate=$(jq --slurpfile legacy "$legacy" '
            if (has("use_default_managed_paths") | not) and
                (.managed_paths as $paths | any($legacy[0].managed_path_catalogs[]; . == $paths))
            then .use_default_managed_paths = true else . end' "$default_catalog") || return 1
        print_info "Install default refresh configuration: $config"
    elif jq -e --slurpfile legacy "$legacy" \
        '(has("use_default_managed_paths") | not) and (.managed_paths as $paths | any($legacy[0].managed_path_catalogs[]; . == $paths))' "$config" >/dev/null; then
        candidate=$(jq --slurpfile defaults "$default_catalog" \
            '.use_default_managed_paths = true | .managed_paths = $defaults[0].managed_paths' "$config")
        print_info "Adopt current default AI catalog; preserve project upstream/cache choices: $config"
    else
        candidate=""
        if ! jq -e '.use_default_managed_paths == true' "$config" >/dev/null; then
            print_info "Preserving custom managed_paths in $config; add mappings from $default_catalog or explicitly set use_default_managed_paths to true to adopt future defaults"
        fi
    fi
    if [[ -n "$candidate" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            temp_config=$(mktemp)
            printf '%s\n' "$candidate" > "$temp_config"
            config="$temp_config"
        else
            manifest_safe_path "$root" .tarnished/refresh.json || return 1
            mkdir -p "$root/.tarnished" || return 1
            temp_config=$(mktemp "$root/.tarnished/.refresh-config.XXXXXX") || return 1
            local config_hash
            if ! printf '%s\n' "$candidate" > "$temp_config" || ! config_hash=$(sha256_file "$temp_config") ||
                ! manifest_current_matches "$root" .tarnished/refresh.json "$config_start_hash" || ! mv -f "$temp_config" "$config"; then
                rm -f "$temp_config"
                print_warning "Refresh configuration changed during preparation or installation failed; preserve it and inspect $config before retrying"
                return 1
            fi
            temp_config=""
            if ! manifest_safe_path "$root" .tarnished/refresh.json || [[ "$(sha256_file "$config")" != "$config_hash" ]]; then
                print_warning "Refresh configuration changed during installation; inspect $config before retrying"
                return 1
            fi
        fi
    fi
    local -a args=(--project-root "$root" --source-dir "$source" --config "$config")
    [[ "$DRY_RUN" == true ]] && args+=(--dry-run)
    local rc=0
    bash "$updater" "${args[@]}" || rc=$?
    [[ -n "$temp_config" ]] && rm -f "$temp_config"
    [[ "$rc" == 0 ]] || return "$rc"

    # Shipped hashes are provenance evidence; an old manifest hash is not.
    local rel=".devcontainer/scripts/refresh-assets.sh" installed_hash desired_hash temp_helper trusted_hash="" helper_proven=false
    if ! manifest_safe_path "$root" "$rel"; then
        print_warning "Container-start updater remains unsafe: $root/$rel; review and copy $updater to that exact path before restarting the container"
        return 0
    fi
    if [[ "$(jq -r '.manifest_version // 0' <<< "$old_manifest")" == 2 ]]; then
        trusted_hash=$(jq -r --arg rel "$rel" '.files[$rel] // empty' <<< "$old_manifest")
    fi
    manifest_load_deleted "$root" "$old_manifest" || return 1
    desired_hash=$(sha256_file "$updater")
    installed_hash=""
    [[ -f "$root/$rel" ]] && installed_hash=$(sha256_file "$root/$rel")
    if [[ "$installed_hash" == "$desired_hash" ]]; then
        print_info "Container-start updater is current: $root/$rel"
        helper_proven=true
    elif [[ -z "$installed_hash" && -z "$trusted_hash" && -z "${MANIFEST_DELETED[$rel]:-}" ]] || [[ -n "$trusted_hash" && "$installed_hash" == "$trusted_hash" ]] || jq -e --arg hash "$installed_hash" 'any(.helper_hashes[]; .sha256 == $hash)' "$legacy" >/dev/null; then
        helper_proven=true
        print_info "Install safe container-start updater: $updater -> $root/$rel"
        if [[ -z "$installed_hash" ]]; then
            print_info "New updater file does not establish container-start wiring. Existing hooks/settings are preserved; check $root/.devcontainer/devcontainer.json and $root/.devcontainer/scripts/post.sh and configure invocation of $root/$rel if needed"
        fi
        if [[ "$DRY_RUN" != true ]]; then
            manifest_safe_path "$root" "$rel" || return 1
            mkdir -p "$root/.devcontainer/scripts" || return 1
            temp_helper=$(mktemp "$root/.devcontainer/scripts/.refresh-updater.XXXXXX") || return 1
            if ! cp -p "$updater" "$temp_helper" || [[ "$(sha256_file "$temp_helper")" != "$desired_hash" ]]; then
                rm -f "$temp_helper"
                print_warning "Cannot prepare safe updater; compare $updater with $root/$rel and retry"
                return 1
            fi
            # Recheck after copying, immediately before the atomic replacement.
            if ! manifest_current_matches "$root" "$rel" "$installed_hash" || ! mv -f "$temp_helper" "$root/$rel"; then
                rm -f "$temp_helper"
                print_warning "Updater changed during preparation or replacement failed; preserved prior baseline for $root/$rel; compare with $updater and retry"
                return 1
            fi
            if ! manifest_current_matches "$root" "$rel" "$desired_hash"; then
                print_warning "Updater changed after replacement; retain prior baseline and inspect $root/$rel before retrying"
                return 1
            fi
        fi
    elif [[ -z "$installed_hash" ]]; then
        print_info "Container-start updater is absent; preserving recorded deletion: $root/$rel. Restore an exact copy from $updater only if you intend to enable it again; existing hooks/settings are preserved"
    else
        print_warning "Container-start updater remains old or locally edited: $root/$rel. Compare it with $updater and explicitly copy the chosen safe updater before restarting the container; custom hooks/settings were preserved"
    fi
    if [[ "$helper_proven" == true && "$DRY_RUN" != true ]]; then
        # Maintain durable proof for the next safe updater release, not only
        # the legacy migration. Version-1 claims remain untrusted.
        manifest_recording_start "$root" || return 1
        manifest_recording_stop
        manifest_load_deleted "$root" "$old_manifest" || return 1
        unset 'MANIFEST_DELETED[$rel]'
        local key hash opts version commit
        if [[ "$(jq -r '.manifest_version // 0' <<< "$old_manifest")" == 2 ]]; then
            while IFS=$'\t' read -r key hash; do
                [[ -n "$key" ]] && MANIFEST_TRACKED["$key"]="$hash"
            done < <(jq -r '.files | to_entries[] | "\(.key)\t\(.value)"' <<< "$old_manifest")
        elif [[ "$(jq -r '.manifest_version // 0' <<< "$old_manifest")" == 1 ]]; then
            print_warning "Legacy manifest ownership claims are untrusted and dropped; other helpers can be adopted with --create-manifest after exact distribution comparison"
        fi
        MANIFEST_TRACKED["$rel"]="$desired_hash"
        opts=$(jq -c '.scaffold_options // empty' <<< "$old_manifest")
        [[ -n "$opts" ]] || opts=$(infer_scaffold_options "$root" "$(if detect_existing_monorepo "$root"; then echo true; else echo false; fi)")
        if [[ "$UPGRADE_MODE" == true ]]; then
            version="$UPSTREAM_VERSION"
            commit="$UPSTREAM_COMMIT"
        else
            version=$(git -C "$SCRIPT_DIR" describe --tags --always 2>/dev/null || echo local)
            commit=$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || echo "")
        fi
        manifest_write "$root" "$version" "$commit" "$opts" || return 1
    fi
}

# Adopt only staged distribution matches; preserve previous trusted baselines.
bootstrap_manifest_scope() {
    local root="$1" opts="$2" stage="$3" module="${4:-}" lang="${5:-}"
    local old='{}'
    if manifest_exists "$root"; then
        old=$(manifest_read "$root") || return 1
        opts=$(jq -c '.scaffold_options' <<< "$old")
    fi
    manifest_options_valid "$opts" || { print_error "Invalid inferred scaffold options; repair project profile or registry"; return 1; }
    local selected
    selected=$(jq -n --argjson opts "$opts" '{scaffold_options:$opts}')
    populate_setup_state_from_manifest "$selected" "$(jq -r '.monorepo' <<< "$opts")" "$lang" "$module"
    if [[ -n "$module" ]]; then
        stage_plugin_run_for_module "$UPSTREAM_DIR" "$stage" "$lang" "$module" || return 1
    else
        stage_plugin_run "$UPSTREAM_DIR" "$stage" || return 1
    fi
    manifest_adopt_distribution "$root" "$stage" "$old" || return 1
    if [[ "$DRY_RUN" == true ]]; then
        print_info "would write $root/.tarnished-manifest.json with ${#MANIFEST_TRACKED[@]} proven helper entries"
    else
        manifest_write "$root" "$UPSTREAM_VERSION" "$UPSTREAM_COMMIT" "$opts" || return 1
        print_success "wrote $root/.tarnished-manifest.json"
    fi
}

run_create_manifest() {
    local target_dir="$1"
    target_dir=$(manifest_physical_root "$target_dir") || { print_error "Unsafe project root"; return 1; }
    validate_maintenance_target "$target_dir" || return 1
    UPGRADE_TARGET_DIR="$target_dir"
    local saved_target_version="$TARGET_VERSION"
    TARGET_VERSION="$FROM_VERSION"
    resolve_target_version || return 1
    TARGET_VERSION="$saved_target_version"
    local stage_root opts is_monorepo=false
    stage_root=$(mktemp -d) || return 1
    detect_existing_monorepo "$target_dir" && is_monorepo=true
    opts=$(infer_scaffold_options "$target_dir" "$is_monorepo")
    print_section "Creating Provenance Manifest"
    if ! bootstrap_manifest_scope "$target_dir" "$opts" "$stage_root/shared"; then
        rm -rf "$stage_root"
        cleanup_upstream_dir
        return 1
    fi
    if [[ "$is_monorepo" == true ]]; then
        local module lang
        while IFS=$'\t' read -r module lang; do
            [[ -d "$target_dir/$module" ]] || continue
            opts=$(infer_scaffold_options "$target_dir/$module" false "$lang")
            mkdir -p "$stage_root/$module"
            if ! bootstrap_manifest_scope "$target_dir/$module" "$opts" "$stage_root/$module" "$module" "$lang"; then
                rm -rf "$stage_root"
                cleanup_upstream_dir
                return 1
            fi
        done < <(jq -r '.modules[] | [.name, .language] | @tsv' "$target_dir/modules.json")
    fi
    rm -rf "$stage_root"
    cleanup_upstream_dir
}

# =============================================================================
# Upgrade Mode (#265 Phase 3)
# =============================================================================

# FR-9: refuse to run --upgrade against a dirty git tree (without --force).
# A non-git target is treated as clean (with a warning) — manifest tracking
# does not require git, but the safety net of "you can `git checkout` if
# something goes wrong" is missing.
#
# Usage: check_git_clean <target_dir>
# Returns: 0 if safe to proceed, 1 if dirty without --force.
check_git_clean() {
    local target_dir="$1"

    if [[ "$FORCE" == true ]]; then
        return 0
    fi

    if ! git -C "$target_dir" rev-parse --is-inside-work-tree &>/dev/null; then
        print_warning "Target is not a git repository — proceeding without clean-tree check"
        return 0
    fi

    if git -C "$target_dir" diff-index --quiet HEAD -- 2>/dev/null; then
        return 0
    fi

    print_error "Target git tree has uncommitted changes."
    print_error "Commit or stash your changes, or pass --force to override."
    return 1
}

# Resolve the upstream tarnished source for --upgrade. When --target-version
# is empty, use SCRIPT_DIR (the in-process tarnished checkout) directly to
# avoid a redundant clone. When set, clone tarnished@<ref> into a fresh
# temp dir.
#
# Sets UPSTREAM_DIR, UPSTREAM_VERSION, UPSTREAM_COMMIT.
# Caller is responsible for cleaning UPSTREAM_DIR if it differs from
# SCRIPT_DIR.
#
# Usage: resolve_target_version
# Returns: 0 on success, 1 on clone failure.
resolve_target_version() {
    if [[ -z "$TARGET_VERSION" ]]; then
        UPSTREAM_DIR="$SCRIPT_DIR"
        UPSTREAM_VERSION=$(git -C "$SCRIPT_DIR" describe --tags --always 2>/dev/null || echo "${REMOTE_BRANCH:-develop}")
        UPSTREAM_COMMIT=$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || echo "")
        return 0
    fi

    # Prefer an available local ref: --from-version must compare its actual
    # distribution bytes, and deterministic/offline adoption needs no clone.
    local resolved
    if resolved=$(git -C "$SCRIPT_DIR" rev-parse --verify "${TARGET_VERSION}^{commit}" 2>/dev/null); then
        UPSTREAM_DIR=$(mktemp -d)/upstream
        mkdir -p "$UPSTREAM_DIR"
        if ! git -C "$SCRIPT_DIR" archive "$resolved" | tar -x -C "$UPSTREAM_DIR"; then
            cleanup_upstream_dir
            return 1
        fi
        UPSTREAM_VERSION="$TARGET_VERSION"
        UPSTREAM_COMMIT="$resolved"
        return 0
    fi

    UPSTREAM_DIR=$(mktemp -d)/upstream
    print_info "Cloning upstream tarnished@${TARGET_VERSION}..."
    if ! git clone --depth 1 --branch "$TARGET_VERSION" --quiet "$REMOTE_REPO_URL" "$UPSTREAM_DIR" 2>/dev/null; then
        # Branch / tag not found; try as a commit by cloning then checking out.
        rm -rf "$UPSTREAM_DIR" 2>/dev/null
        if ! git clone --quiet "$REMOTE_REPO_URL" "$UPSTREAM_DIR" 2>/dev/null; then
            print_error "Failed to clone upstream tarnished from $REMOTE_REPO_URL"
            return 1
        fi
        if ! git -C "$UPSTREAM_DIR" checkout --quiet "$TARGET_VERSION" 2>/dev/null; then
            print_error "Failed to resolve --target-version: $TARGET_VERSION"
            return 1
        fi
    fi

    UPSTREAM_VERSION="$TARGET_VERSION"
    UPSTREAM_COMMIT=$(git -C "$UPSTREAM_DIR" rev-parse HEAD 2>/dev/null || echo "")
    return 0
}

# Cleanup helper for resolve_target_version's tmp clone.
cleanup_upstream_dir() {
    if [[ -n "${UPSTREAM_DIR:-}" ]] && [[ "$UPSTREAM_DIR" != "$SCRIPT_DIR" ]] && [[ -d "$UPSTREAM_DIR" ]]; then
        case "$UPSTREAM_DIR" in
            /tmp/*) rm -rf "$(dirname "$UPSTREAM_DIR")" 2>/dev/null || true ;;
        esac
    fi
}

# Render template placeholders in an upgrade staging tree.
#
# The staged plugin pipeline copies template files verbatim, so staged
# copies still carry {{PROJECT_NAME}} / {{AI_PROFILE}} / {{AI_PRIMARY_AGENT}}
# / {{AI_REVIEW_AGENT}} tokens, while the manifest holds hashes of the
# *rendered* files written at the end of scaffold. Without this pass
# manifest_decide sees `current == old && new != old` and emits UPDATE,
# writing raw placeholders back over correctly rendered downstream files.
#
# Most placeholder-bearing files escape that because they sit in
# MANIFEST_EXCLUDE_GLOBS (CLAUDE.md, AGENTS.md, README.md,
# docker-compose.yml, .devcontainer/devcontainer.json). The exposed set is
# .tarnished/agent-profile.json and .tarnished/workflows/*.md — the
# lifecycle contract files — so the regression only fires when one of
# those changes upstream.
#
# The agent selection comes from the manifest: populate_setup_state_from_manifest
# re-derives it (identifier keys, else the target profile, else the legacy
# keys) before staging, and the manifest is the declared
# source of truth for what was originally selected. Target files are only a
# compatibility fallback for manifests written before those keys existed —
# inferring the profile from whether .codex/config.toml happens to exist
# would silently demote a Codex reviewer to "Manual review" if the user
# deleted that file.
#
# The project name has no manifest field, so it is recovered from the
# target. Both values are interpolated into a sed program by
# replace_placeholders, so anything that is not a plain identifier is
# rejected rather than escaped-and-hoped-for.
#
# Usage: stage_render_placeholders <staging_dir> <target_dir>
stage_render_placeholders() {
    local staging_dir="$1"
    local target_dir="$2"

    if [[ -z "$target_dir" ]] || [[ ! -d "$target_dir" ]]; then
        print_warning "staging render: target directory unavailable, skipping placeholder rendering"
        return 0
    fi

    local ai_profile="$AI_PROFILE"
    local primary_agent="$AI_PRIMARY_AGENT"
    local review_agent="$AI_REVIEW_AGENT"
    local primary_id="$AI_PRIMARY_ID"
    local review_id="$AI_REVIEW_ID"
    local installed="${AI_INSTALLED_AGENTS[*]}"

    case "$ai_profile" in
        claude-main | codex-main | dual) ;;
        *)
            # No resolved selection reached this worker. Fall back to the
            # target's own profile through the same read-back as
            # populate_setup_state_from_manifest, as one selection.
            local selection
            selection=$(agent_selection_for_target "$target_dir" '{}') || return 0
            ai_profile=$(jq -r .ai_profile <<< "$selection")
            primary_agent=$(jq -r .primary_display <<< "$selection")
            review_agent=$(jq -r .review_display <<< "$selection")
            primary_id=$(jq -r .primary <<< "$selection")
            review_id=$(jq -r .review <<< "$selection")
            installed=$(jq -r '.installed | join(" ")' <<< "$selection")
            ;;
    esac

    # `.devcontainer/devcontainer.json` carries the rendered
    # {{PROJECT_NAME}} in its "name" field and is user-owned (it is in
    # MANIFEST_EXCLUDE_GLOBS), so it survives upgrades and is the most
    # faithful record of the name the project was scaffolded with. Fall
    # back to the directory basename, which is what the scaffold prompt
    # itself defaults to.
    local project_name=""
    local devcontainer_json="${target_dir}/.devcontainer/devcontainer.json"
    if [[ -f "$devcontainer_json" ]]; then
        project_name=$(jq -r '.name // empty' "$devcontainer_json" 2>/dev/null || echo "")
    fi
    if ! _is_safe_placeholder_value "$project_name"; then
        project_name="$(basename "$(cd "$target_dir" && pwd)")"
    fi
    if ! _is_safe_placeholder_value "$project_name"; then
        print_warning "staging render: cannot recover a usable project name; skipping placeholder rendering"
        return 0
    fi

    replace_placeholders "$staging_dir" "$project_name" "$ai_profile" \
        "$primary_agent" "$review_agent" "$primary_id" "$review_id" "$installed"
}

# A placeholder value is safe when it is a plain identifier: it ends up
# inside a sed replacement, inside JSON, and inside shell-adjacent files
# such as docker-compose service names. Anything else (an unrendered
# {{token}}, a sed metacharacter, a newline, a quote) is rejected.
#
# Usage: _is_safe_placeholder_value <value>
_is_safe_placeholder_value() {
    local v="$1"
    [[ -n "$v" ]] || return 1
    [[ "$v" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || return 1
    return 0
}

# Launch staging in a fresh Bash process. A caller's `if ! stage...` must
# not disable errexit inside sourced plugins and conceal a partial inventory.
stage_distribution() {
    local mode="$1" upstream="$2" stage="$3" lang="${4:-}" module="${5:-}"
    local scratch inventory state rel hash
    scratch=$(mktemp -d) || return 1
    inventory="$scratch/inventory"
    state="$scratch/options.sh"
    if ! declare -p SELECTED_LANGUAGES SELECTED_SERVICES MONOREPO_MODE IS_ADD_MODULE_MODE MODULES \
        ADD_MODULE_NAME ADD_MODULE_LANG CODEX_ENABLED AI_PROFILE AI_PRIMARY_AGENT AI_REVIEW_AGENT \
        AI_PRIMARY_ID AI_REVIEW_ID AI_INSTALLED_AGENTS \
        GITHUB_ACTIONS_ENABLED AUTO_TAG_ENABLED POSTGRESQL_ENABLED MYSQL_ENABLED REDIS_ENABLED \
        CELERY_ENABLED UPGRADE_TARGET_DIR UPGRADE_MODE PROJECT_NAME > "$state"; then
        rm -rf "$scratch"
        return 1
    fi
    if ! bash -e -o pipefail -c '
        source "$1"
        source "$2"
        source "$SCRIPT_DIR/scripts/lib/manifest.sh"
        SKIP_CONFIRM=true
        skip_confirm=true
        OVERWRITE_ALL=true
        [[ -f "$4/templates/core/plugin.sh" ]] || { print_error "Incomplete distribution: core plugin missing"; exit 1; }
        if [[ "$3" == module ]]; then
            _stage_plugin_run_for_module "$4" "$5" "$6" "$7"
        else
            _stage_plugin_run "$4" "$5"
        fi
        # Upgrades must never install an old refresher, even if a later helper
        # or module fails before root AI maintenance. Historical bootstrap still
        # compares the selected distribution bytes without this substitution.
        refresh_rel=".devcontainer/scripts/refresh-assets.sh"
        if [[ "$UPGRADE_MODE" == true && -f "$5/$refresh_rel" ]]; then
            manifest_safe_path "$5" "$refresh_rel"
            cp -p "$SCRIPT_DIR/templates/core/$refresh_rel" "$5/$refresh_rel"
        fi
        manifest_walk_directory "$5" > "$8"
    ' bash "$SCRIPT_DIR/setup.sh" "$state" "$mode" "$upstream" "$stage" "$lang" "$module" "$inventory"; then
        print_error "Staging failed; no maintenance ownership decisions were applied"
        rm -rf "$scratch"
        return 1
    fi
    unset MANIFEST_TRACKED
    declare -gA MANIFEST_TRACKED
    while IFS=$'\t' read -r rel hash; do
        [[ -n "$rel" ]] && MANIFEST_TRACKED["$rel"]="$hash"
    done < "$inventory"
    rm -rf "$scratch"
}

stage_plugin_run() { stage_distribution root "$1" "$2"; }
stage_plugin_run_for_module() { stage_distribution module "$1" "$2" "$3" "$4"; }

# Run the loaded plugin pipeline (copies + dockerfile + post-copy) against a
# scratch staging directory. The recording wrapper in copy_with_confirm
# populates MANIFEST_TRACKED with each emitted file. When this returns,
# MANIFEST_TRACKED holds the new-version hashes for the active scope.
#
# Usage: stage_plugin_run <upstream_dir> <staging_dir>
_stage_plugin_run() {
    local upstream_dir="$1"
    local staging_dir="$2"

    # Pre-seed the staging tree so plugins can append to expected files
    # (Dockerfile.dev / post.sh / devcontainer.json).
    mkdir -p "$staging_dir/.devcontainer/scripts"
    mkdir -p "$staging_dir/.claude"
    mkdir -p "$staging_dir/.github/workflows"
    mkdir -p "$staging_dir/docker"

    manifest_recording_start "$staging_dir"
    # The execute_plugin_* helpers source plugins from LOADED_PLUGINS and
    # call plugin_copy / plugin_dockerfile / plugin_post_copy. We need to
    # temporarily point LOADED_PLUGINS at the upstream's templates so
    # SOURCE files are read from there.
    #
    # The plugins themselves discover their own files via PLUGIN_DIR (set
    # at the top of each plugin.sh from BASH_SOURCE), so re-sourcing them
    # from upstream recomputes PLUGIN_DIR correctly.
    local saved_templates="$TEMPLATES_DIR"
    TEMPLATES_DIR="${upstream_dir}/templates"
    load_selected_plugins
    execute_plugin_copies "$staging_dir"
    execute_plugin_dockerfiles "$staging_dir"
    execute_plugin_post_copies "$staging_dir"
    TEMPLATES_DIR="$saved_templates"
    manifest_recording_stop

    # Render placeholders before hashing, so NEW_HASHES describes the
    # files that would actually land in the target.
    stage_render_placeholders "$staging_dir" "$UPGRADE_TARGET_DIR"


}

# Per-module variant of stage_plugin_run. Bypasses the monorepo dispatch
# in execute_plugin_post_copies (which doubles up plugin_post_copy_shared
# at the wrong root and nests plugin_post_copy_module under <root>/<name>
# — review.md Critical #2). Instead, sources the language plugin
# directly and calls plugin_post_copy_module(staging_dir, module_name)
# so the emitted relative paths line up with the per-module manifest's
# keys.
#
# Usage: stage_plugin_run_for_module <upstream_dir> <staging_dir> <lang> <module_name>
_stage_plugin_run_for_module() {
    local upstream_dir="$1"
    local staging_dir="$2"
    local lang="$3"
    local module_name="$4"

    if [[ -z "$lang" ]]; then
        print_error "stage_plugin_run_for_module: language required"
        return 1
    fi

    local plugin_path="${upstream_dir}/templates/languages/${lang}/plugin.sh"
    if [[ ! -f "$plugin_path" ]]; then
        print_error "language plugin not found: $plugin_path"
        return 1
    fi

    manifest_recording_start "$staging_dir"
    unset_plugin_functions
    # shellcheck disable=SC1090
    source "$plugin_path"
    if declare -f plugin_post_copy_module > /dev/null; then
        plugin_post_copy_module "$staging_dir" "$module_name"
    elif declare -f plugin_post_copy > /dev/null; then
        # Fallback for plugins that haven't been split yet (#263 contract
        # supports the legacy single plugin_post_copy as a back-compat
        # shim). In that case the plugin treats its argument as the
        # module's working directory directly.
        plugin_post_copy "$staging_dir"
    fi
    unset_plugin_functions
    manifest_recording_stop

    # Placeholder values are monorepo-root scoped (PROJECT_NAME is the
    # monorepo name at scaffold time), so derive them from the upgrade
    # target root rather than from the module staging directory.
    stage_render_placeholders "$staging_dir" "$UPGRADE_TARGET_DIR"


}

# Drive a single upgrade scope. Reads the existing manifest, stages plugins
# at the upstream, dispatches the FR-4 lifecycle per file, and writes the
# new manifest.
#
# Usage: apply_decisions_for_scope <scope_root> <staging_dir> <scope_label>
# Returns: 0 on success.
apply_decisions_for_scope() {
    local scope_root="$1"
    local staging_dir="$2"
    local scope_label="$3"

    if ! manifest_exists "$scope_root"; then
        print_error "no manifest at $scope_root — run 'setup.sh --create-manifest' first"
        return 1
    fi

    local old_json
    if ! old_json=$(manifest_read "$scope_root"); then
        return 1
    fi

    # Version 1 recorded arbitrary project bytes and is never ownership proof.
    declare -A OLD_HASHES=()
    local path hash legacy=false
    [[ "$(jq -r '.manifest_version' <<< "$old_json")" == 1 ]] && legacy=true
    while IFS=$'\t' read -r path hash; do
        [[ -z "$path" ]] && continue
        if ! _manifest_path_eligible "$path" || [[ "$legacy" == true ]]; then
            print_warning "Preserving unproven legacy/project entry and dropping its ownership claim: $scope_root/$path; compare with $staging_dir/$path before explicit adoption"
            continue
        fi
        OLD_HASHES["$path"]="$hash"
    done < <(jq -r '.files | to_entries[] | "\(.key)\t\(.value)"' <<< "$old_json")

    # Snapshot new hashes from the staged run that just populated
    # MANIFEST_TRACKED. Copy now because subsequent operations may clear
    # the global.
    declare -A NEW_HASHES=()
    local k
    for k in "${!MANIFEST_TRACKED[@]}"; do
        NEW_HASHES["$k"]="${MANIFEST_TRACKED[$k]}"
    done

    # Deletion intent is not a trusted content baseline. Keep legacy missing
    # helpers absent across subsequent v2 reconciliations.
    manifest_load_deleted "$scope_root" "$old_json" || return 1

    # Reset tallies for this scope.
    manifest_tally_reset

    # Build the union of paths to consider.
    declare -A ALL_PATHS=()
    for k in "${!OLD_HASHES[@]}"; do
        ALL_PATHS["$k"]=1
    done
    for k in "${!NEW_HASHES[@]}"; do
        ALL_PATHS["$k"]=1
    done
    for k in "${!MANIFEST_DELETED[@]}"; do
        ALL_PATHS["$k"]=1
    done

    local rel old current new staging_path target_path decision
    local apply_failures=0
    declare -A INSTALLED_HASHES=()
    for k in "${!OLD_HASHES[@]}"; do INSTALLED_HASHES["$k"]="${OLD_HASHES[$k]}"; done
    for rel in "${!ALL_PATHS[@]}"; do
        old="${OLD_HASHES[$rel]:-}"
        new="${NEW_HASHES[$rel]:-}"
        target_path="${scope_root}/${rel}"
        staging_path="${staging_dir}/${rel}"
        if ! manifest_safe_path "$scope_root" "$rel" || ! manifest_safe_path "$staging_dir" "$rel"; then
            print_warning "Unsafe maintenance path preserved: $target_path; review symlink/directory collision against $staging_path"
            continue
        fi
        if [[ -f "$target_path" ]]; then
            current=$(sha256_file "$target_path")
        else
            current=""
        fi
        decision=$(manifest_decide "$old" "$current" "$new")
        if [[ -n "${MANIFEST_DELETED[$rel]:-}" && -z "$current" ]]; then
            decision=SKIP_USER_DELETED
        fi
        # Per review.md Critical #4: do NOT swallow manifest_apply
        # failures — a partial cp/rm corrupts the lifecycle invariant.
        # Count failures and abort before the manifest is rewritten.
        if ! manifest_apply "$decision" "$rel" "$staging_path" "$target_path" "$current" "$new"; then
            print_error "manifest_apply failed for: $rel (decision=$decision)"
            ((apply_failures++)) || true
        elif [[ "$decision" == NEW || "$decision" == UPDATE || ( "$decision" == NOOP && -n "$new" ) ]]; then
            INSTALLED_HASHES["$rel"]="$new"
            unset 'MANIFEST_DELETED[$rel]'
        elif [[ "$decision" == PRUNE ]]; then
            unset 'INSTALLED_HASHES[$rel]'
        fi
    done

    if [[ "$apply_failures" -gt 0 ]]; then
        print_error "Aborting upgrade for scope '${scope_label:-shared}': $apply_failures file(s) failed to apply."
        print_error "Manifest has NOT been rewritten; the target tree may be in a partially-updated state."
        return 1
    fi

    # Write the new manifest. NEW_HASHES holds the new hashes from the
    # staged run; transfer to MANIFEST_TRACKED and write.
    if [[ "${DRY_RUN:-false}" != true ]]; then
        unset MANIFEST_TRACKED
        declare -gA MANIFEST_TRACKED
        for k in "${!INSTALLED_HASHES[@]}"; do
            MANIFEST_TRACKED["$k"]="${INSTALLED_HASHES[$k]}"
        done

        # Per review.md Suggestion #2: preserve scaffold_options from the
        # existing manifest rather than re-inferring from the (mutated)
        # filesystem — the manifest is the source of truth for what was
        # originally selected, and re-inference can drop entries when
        # users delete language marker files.
        local opts
        opts="$(echo "$old_json" | jq -c '.scaffold_options')"
        if ! manifest_write "$scope_root" "$UPSTREAM_VERSION" "$UPSTREAM_COMMIT" "$opts"; then
            print_error "failed to write manifest: $(manifest_path "$scope_root")"
            return 1
        fi
    fi

    manifest_summary_print "$(echo "$old_json" | jq -r .tarnished_version)" "$UPSTREAM_VERSION" "$scope_label"
}

# Top-level orchestrator for `setup.sh --upgrade`. Computes the set of
# scopes to process based on --shared-only / --module / target's monorepo
# state, then drives each scope through apply_decisions_for_scope.
#
# Usage: run_upgrade <target_dir>
# Returns: 0 on success.
run_upgrade() {
    local target_dir="$1"
    target_dir=$(manifest_physical_root "$target_dir") || { print_error "Unsafe project root"; return 1; }

    if [[ ! -d "$target_dir" ]]; then
        print_error "upgrade: target directory not found: $target_dir"
        return 1
    fi

    # Published for stage_render_placeholders. The scaffold-path global
    # TARGET_DIR is never set in upgrade mode, and the staging helpers are
    # called from several scopes, so the target is carried as a global
    # rather than threaded through every signature.
    UPGRADE_TARGET_DIR="$target_dir"
    validate_maintenance_target "$target_dir" || return 1

    local is_monorepo=false
    if detect_existing_monorepo "$target_dir"; then
        is_monorepo=true
    fi

    if [[ "$SHARED_ONLY" == true ]] && [[ "$is_monorepo" != true ]]; then
        print_warning "--shared-only has no effect on single-mode targets; ignoring"
        SHARED_ONLY=false
    fi

    if [[ ${#UPGRADE_MODULES[@]} -gt 0 ]] && [[ "$is_monorepo" != true ]]; then
        print_error "--module is monorepo-only; this target has no modules.json"
        return 1
    fi

    # Validate explicit scopes before any root AI/config/helper mutation.
    local req process_root=true helper_ready=true
    for req in "${UPGRADE_MODULES[@]}"; do
        if ! jq -e --arg name "$req" 'any(.modules[]; .name == $name)' "$target_dir/modules.json" >/dev/null; then
            print_error "module '$req' not found in modules.json"
            return 1
        fi
    done
    if [[ ${#UPGRADE_MODULES[@]} -gt 0 && "$SHARED_ONLY" != true ]]; then
        process_root=false
    fi
    # Capture helper eligibility before AI maintenance can dirty tracked files.
    if ! manifest_exists "$target_dir"; then
        print_error "no .tarnished-manifest.json at $target_dir"
        print_error "Run 'setup.sh --create-manifest' first to bootstrap the manifest."
        helper_ready=false
    elif ! check_git_clean "$target_dir"; then
        helper_ready=false
    fi
    resolve_target_version || return 1
    trap cleanup_upstream_dir EXIT
    if [[ "$process_root" == true ]] &&
        [[ "$target_dir" == "$SCRIPT_DIR" || "$target_dir" == "$SCRIPT_DIR/"* || "$SCRIPT_DIR" == "$target_dir/"* ||
           "$target_dir" == "$UPSTREAM_DIR" || "$target_dir" == "$UPSTREAM_DIR/"* || "$UPSTREAM_DIR" == "$target_dir/"* ]]; then
        print_error "Refresh source/target overlap; invoke a separate Tarnished checkout from the downstream project"
        return 1
    fi
    if [[ "$helper_ready" != true ]]; then
        if [[ "$process_root" == true ]]; then
            print_warning "Runtime helpers skipped because manifest/clean-tree prerequisites failed; continuing distributed AI refresh. Overall upgrade remains unsuccessful; resolve the helper diagnostic and retry."
            run_refresh "$target_dir" "$UPSTREAM_DIR" || return 1
        fi
        return 1
    fi

    print_section "Upgrade"
    print_info "target: $target_dir"
    print_info "tarnished_version → ${UPSTREAM_VERSION}"
    if [[ "$DRY_RUN" == true ]]; then
        print_info "(dry-run: no files will be modified)"
    fi

    local old_root_json old_version
    old_root_json=$(manifest_read "$target_dir") || return 1
    old_version=$(echo "$old_root_json" | jq -r '.tarnished_version')

    # Print the top-of-summary header once for the entire run; per-scope
    # sections are appended via manifest_summary_print(scope_label).
    {
        printf '\n'
        printf 'Tarnished upgrade summary (%s → %s)\n' "$old_version" "$UPSTREAM_VERSION"
        printf '─────────────────────────────────────────────\n'
    } >&2

    # Drive scopes.
    if [[ "$is_monorepo" == true ]]; then
        # Determine which modules to touch.
        local modules=()
        local m
        while IFS= read -r m; do
            [[ -n "$m" ]] && modules+=("$m")
        done < <(list_module_names "$target_dir")

        if [[ ${#UPGRADE_MODULES[@]} -gt 0 ]]; then
            # Validate each requested module exists.
            local req
            for req in "${UPGRADE_MODULES[@]}"; do
                local found=false
                for m in "${modules[@]}"; do
                    [[ "$m" == "$req" ]] && { found=true; break; }
                done
                if [[ "$found" != true ]]; then
                    print_error "module '$req' not found in modules.json"
                    return 1
                fi
            done
            # Limit modules to the requested set (and disable shared
            # processing implicitly unless --shared-only is also given).
            modules=("${UPGRADE_MODULES[@]}")
        fi

        # --- Shared (root) scope --------------------------------------
        # Process shared when:
        #   (a) no scope filters at all (default — process everything), OR
        #   (b) --shared-only is set (with or without --module: design
        #       allows both; review.md W2), OR
        #   (c) --shared-only is set AND no --module given.
        # Skip shared when --module foo is given without --shared-only
        # (the user explicitly asked for a module-only refresh).
        local process_shared=true
        if [[ ${#UPGRADE_MODULES[@]} -gt 0 ]] && [[ "$SHARED_ONLY" != true ]]; then
            process_shared=false
        fi

        if [[ "$process_shared" == true ]]; then
            # Set up plugin selection from the old manifest's
            # scaffold_options so the staged run reproduces the original
            # scaffold flavor.
            populate_setup_state_from_manifest "$old_root_json" true
            local stage_dir
            stage_dir=$(mktemp -d)/stage-shared
            mkdir -p "$stage_dir"
            stage_plugin_run "$UPSTREAM_DIR" "$stage_dir"
            apply_decisions_for_scope "$target_dir" "$stage_dir" "shared" || return 1
            rm -rf "$(dirname "$stage_dir")" 2>/dev/null || true
        fi

        # Per-module scopes. Process when either:
        #   - --module foo[ ...] was given (process the named modules), OR
        #   - no scope filters at all (process all modules).
        # Skip when --shared-only is set and no --module was given.
        local process_modules=true
        if [[ "$SHARED_ONLY" == true ]] && [[ ${#UPGRADE_MODULES[@]} -eq 0 ]]; then
            process_modules=false
        fi

        if [[ "$process_modules" == true ]]; then
            # --- Per-module scopes ----------------------------------------
            local module_scope_root module_old_json module_lang
            for m in "${modules[@]}"; do
                module_scope_root="$target_dir/$m"
                if ! manifest_exists "$module_scope_root"; then
                    print_warning "module '$m' has no manifest — skipping (run --create-manifest to bootstrap)"
                    continue
                fi
                module_old_json=$(manifest_read "$module_scope_root") || continue
                module_lang=$(echo "$module_old_json" | jq -r '.scaffold_options.languages[0] // empty')
                if [[ -z "$module_lang" ]]; then
                    print_warning "module '$m' has no language in scaffold_options — skipping"
                    continue
                fi

                local mstage
                mstage=$(mktemp -d)/stage-"$m"
                mkdir -p "$mstage"
                # Per review.md Critical #2: do NOT route per-module
                # staging through the standard execute_plugin_post_copies
                # monorepo dispatch — that would write shared edits to
                # the module dir and nest plugin_post_copy_module under
                # <module>/<module>. Use the dedicated direct-dispatch
                # helper instead.
                stage_plugin_run_for_module "$UPSTREAM_DIR" "$mstage" "$module_lang" "$m"
                apply_decisions_for_scope "$module_scope_root" "$mstage" "$m" || return 1
                rm -rf "$(dirname "$mstage")" 2>/dev/null || true
            done
        fi
    else
        # Single-mode target.
        populate_setup_state_from_manifest "$old_root_json" false
        local stage_dir
        stage_dir=$(mktemp -d)/stage
        mkdir -p "$stage_dir"
        stage_plugin_run "$UPSTREAM_DIR" "$stage_dir"
        apply_decisions_for_scope "$target_dir" "$stage_dir" ""
        local rc=$?
        rm -rf "$(dirname "$stage_dir")" 2>/dev/null || true
        [[ $rc -eq 0 ]] || return 1
    fi

    if [[ "$process_root" == true ]]; then
        run_refresh "$target_dir" "$UPSTREAM_DIR" || return 1
    fi

    {
        printf '─────────────────────────────────────────────\n'
        if [[ "$DRY_RUN" == true ]]; then
            printf '  Dry-run; no files were modified.\n'
        else
            printf '  Manifest updated.\n'
        fi
    } >&2

    return 0
}

# Populate setup.sh's plugin/option globals from a manifest's
# scaffold_options so that load_selected_plugins picks the same flavors
# the project was originally scaffolded with.
#
# Usage: populate_setup_state_from_manifest <manifest_json> <is_root_scope> [<single_lang>] [<module_name>]
populate_setup_state_from_manifest() {
    local manifest_json="$1"
    local is_root_scope="$2"
    local single_lang="${3:-}"
    local module_name="${4:-}"

    # Reset per-run selections.
    SELECTED_LANGUAGES=()
    SELECTED_SERVICES=()
    POSTGRESQL_ENABLED=false
    MYSQL_ENABLED=false
    REDIS_ENABLED=false
    CELERY_ENABLED=false
    GITHUB_ACTIONS_ENABLED=false
    AUTO_TAG_ENABLED=false
    CODEX_ENABLED=false
    ZED_ENABLED=false
    AI_PROFILE="claude-main"
    AI_PROFILE_SET=false
    AI_PRIMARY_AGENT="Claude Code"
    AI_REVIEW_AGENT="Manual review"
    AI_PRIMARY_REQUESTED=""
    AI_REVIEW_REQUESTED=""
    AI_INSTALL_REQUESTED=()
    AI_PRIMARY_ID="claude"
    AI_REVIEW_ID="none"
    AI_INSTALLED_AGENTS=("claude")
    LOADED_PLUGINS=()
    PLUGIN_NAMES=()

    if [[ -n "$single_lang" ]]; then
        SELECTED_LANGUAGES+=("$single_lang")
    else
        local lang
        while IFS= read -r lang; do
            [[ -n "$lang" ]] && SELECTED_LANGUAGES+=("$lang")
        done < <(echo "$manifest_json" | jq -r '.scaffold_options.languages[]?')
    fi

    local svc
    while IFS= read -r svc; do
        case "$svc" in
            postgresql) POSTGRESQL_ENABLED=true; SELECTED_SERVICES+=("postgresql") ;;
            mysql)      MYSQL_ENABLED=true;      SELECTED_SERVICES+=("mysql") ;;
            redis)      REDIS_ENABLED=true;      SELECTED_SERVICES+=("redis") ;;
            celery)     CELERY_ENABLED=true;     SELECTED_SERVICES+=("celery") ;;
        esac
    done < <(echo "$manifest_json" | jq -r '.scaffold_options.services[]?')

    GITHUB_ACTIONS_ENABLED=$(echo "$manifest_json" | jq -r '.scaffold_options.github_actions_enabled // false')
    AUTO_TAG_ENABLED=$(echo "$manifest_json" | jq -r '.scaffold_options.auto_tag_enabled // false')
    ZED_ENABLED=$(echo "$manifest_json" | jq -r '.scaffold_options.zed_enabled // false')
    MONOREPO_MODE=$(echo "$manifest_json" | jq -r '.scaffold_options.monorepo // false')

    # Agent selection (#335 §Data Flow 3): manifest identifier keys, then the
    # target profile's, then the legacy keys. Dual survives because each
    # source is read together with its own ai_profile.
    local agent_options agent_selection
    agent_options=$(echo "$manifest_json" | jq -c '.scaffold_options // {}')
    agent_selection=$(agent_selection_for_target "${UPGRADE_TARGET_DIR:-$PWD}" "$agent_options") ||
        return 1
    apply_agent_selection "$agent_selection"

    # In monorepo per-module scopes we want the language plugins to take
    # the _module path, not _shared. Easiest way: pretend we're in
    # add-module mode for that module.
    if [[ "$is_root_scope" != true ]] && [[ -n "$module_name" ]]; then
        IS_ADD_MODULE_MODE=true
        ADD_MODULE_NAME="$module_name"
        ADD_MODULE_LANG="$single_lang"
        MODULES=("${module_name}:${single_lang}")
    else
        IS_ADD_MODULE_MODE=false
        ADD_MODULE_NAME=""
        ADD_MODULE_LANG=""
        MODULES=()
    fi

    PROJECT_NAME="$(basename "$(pwd)")"
}

# =============================================================================
# Main Setup Flow
# =============================================================================

main() {
    print_header

    # Check dependencies
    if ! check_dependencies; then
        exit 1
    fi

    # Parse arguments
    parse_arguments "$@"

    # Manifest modes (#265) short-circuit before any scaffold work. They
    # operate on existing project trees and have nothing to do with
    # project name, language selection, or plugin pipelines.
    if [[ "$CREATE_MANIFEST_MODE" == true ]]; then
        # shellcheck disable=SC1091
        source "${SCRIPT_DIR}/scripts/lib/manifest.sh"
        run_create_manifest "$(pwd)"
        exit $?
    fi

    if [[ "$UPGRADE_MODE" == true ]]; then
        # shellcheck disable=SC1091
        source "${SCRIPT_DIR}/scripts/lib/manifest.sh"
        run_upgrade "$(pwd)"
        exit $?
    fi

    # Setup's target has always been the working directory; PROJECT_NAME
    # renders scaffold placeholders and does not select another directory.
    if [[ "$IS_ADD_MODULE_MODE" != true ]] && { [[ "$REFRESH_MODE" == true ]] || existing_tarnished_project "$(pwd)"; }; then
        if scaffold_flags_supplied; then
            print_error "Existing Tarnished project: use --refresh for AI assets or --add-module <name> --lang <language>; scaffold flags (including --overwrite) are not maintenance permission"
            exit 1
        fi
        source "${SCRIPT_DIR}/scripts/lib/manifest.sh"
        run_refresh "$(pwd)"
        exit $?
    fi

    # Get project name
    if [[ -z "$PROJECT_NAME" ]]; then
        local default_name
        default_name=$(get_default_project_name)

        if check_tty_available; then
            PROJECT_NAME=$(prompt_input "Enter project name" "$default_name")
        else
            if [[ -n "$default_name" ]]; then
                PROJECT_NAME="$default_name"
            else
                print_error "Project name required in non-interactive mode"
                exit 1
            fi
        fi
    fi

    # Validate project name
    if ! validate_project_name "$PROJECT_NAME"; then
        exit 1
    fi

    print_info "Project name: $PROJECT_NAME"

    # Resolve operating mode (single | monorepo init | add-module). Populates
    # MONOREPO_MODE, IS_ADD_MODULE_MODE, MODULES, and SELECTED_LANGUAGES.
    # Single mode (the only mode in pre-#263 setup.sh) is the no-op default.
    resolve_setup_mode

    # In add-module mode, check for module-name collisions before doing any
    # work so the user can decline without partial writes (FR-9).
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        check_add_module_conflict
    fi

    # Select language if not specified (single-mode only — monorepo derives
    # SELECTED_LANGUAGES from MODULES inside resolve_setup_mode).
    if [[ "$MONOREPO_MODE" != true ]] && [[ ${#SELECTED_LANGUAGES[@]} -eq 0 ]]; then
        prompt_language_selection
    fi

    # In add-module mode, filter the service-selection menu to only the
    # services not already present in the existing docker-compose.yml.
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        filter_available_services_for_add_module
    fi

    # Select services if not specified
    if [[ ${#SELECTED_SERVICES[@]} -eq 0 ]]; then
        prompt_service_selection
    fi

    # Prompt for optional features if in interactive mode. In add-module mode
    # these plugins are skipped by load_selected_plugins (they own root assets
    # already installed by the original --monorepo init), so prompting would
    # create a silent no-op (Warning #5 from #263 review).
    if check_tty_available && [[ "$IS_ADD_MODULE_MODE" != true ]]; then
        prompt_agent_selection

        # Ask about project-integration
        if [[ "$GITHUB_ACTIONS_ENABLED" != true ]]; then
            echo "" > /dev/tty
            echo -n "Enable GitHub Project integration workflows? (y/n) [n]: " > /dev/tty
            local github_response
            read -r github_response < /dev/tty
            if [[ "$github_response" == "y" || "$github_response" == "Y" ]]; then
                GITHUB_ACTIONS_ENABLED=true
            fi
        fi

        # Ask about auto-tag (independent from project-integration)
        if [[ "$AUTO_TAG_ENABLED" != true ]]; then
            echo "" > /dev/tty
            echo -n "Enable auto-tag workflow? (y/n) [n]: " > /dev/tty
            local autotag_response
            read -r autotag_response < /dev/tty
            if [[ "$autotag_response" == "y" || "$autotag_response" == "Y" ]]; then
                AUTO_TAG_ENABLED=true
            fi
        fi

        # Ask about Zed editor support (independent from the AI profile)
        if [[ "$ZED_ENABLED" != true ]]; then
            echo "" > /dev/tty
            echo -n "Enable Zed editor support? (y/n) [n]: " > /dev/tty
            local zed_response
            read -r zed_response < /dev/tty
            if [[ "$zed_response" == "y" || "$zed_response" == "Y" ]]; then
                ZED_ENABLED=true
            fi
        fi
    fi

    # Same reasoning for the explicit CLI flags — emit a one-time warning if
    # the user passed them with --add-module so they know they will be no-ops.
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        local agent_flag
        for agent_flag in "${AI_INSTALL_REQUESTED[@]}"; do
            print_warning "--${agent_flag} is ignored in add-module mode (AI agents were set up by the original --monorepo init)"
        done
        AI_INSTALL_REQUESTED=()
        if [[ -n "$AI_PRIMARY_REQUESTED" ]]; then
            print_warning "--primary is ignored in add-module mode (AI agents were set up by the original --monorepo init)"
            AI_PRIMARY_REQUESTED=""
        fi
        if [[ -n "$AI_REVIEW_REQUESTED" ]]; then
            print_warning "--reviewer is ignored in add-module mode (AI agents were set up by the original --monorepo init)"
            AI_REVIEW_REQUESTED=""
        fi
        if [[ "$ZED_ENABLED" == true ]]; then
            print_warning "--zed is ignored in add-module mode (already set up by --monorepo init)"
            ZED_ENABLED=false
        fi
        if [[ "$GITHUB_ACTIONS_ENABLED" == true ]]; then
            print_warning "--github-actions is ignored in add-module mode (already installed by the original --monorepo init)"
            GITHUB_ACTIONS_ENABLED=false
        fi
        if [[ "$AUTO_TAG_ENABLED" == true ]]; then
            print_warning "--auto-tag is ignored in add-module mode (already installed by the original --monorepo init)"
            AUTO_TAG_ENABLED=false
        fi
        if [[ "$AI_PROFILE_SET" == true ]]; then
            print_warning "--ai-profile is ignored in add-module mode (AI workflow assets were set up by the original --monorepo init)"
            AI_PROFILE="claude-main"
            AI_PROFILE_SET=false
        fi
    fi

    # Final agent selection (#335): the CLI inputs, or the prompt's answers.
    local agent_selection
    agent_selection=$(resolve_cli_agent_selection) || exit 1
    apply_agent_selection "$agent_selection"

    # Confirm settings
    print_section "Setup Configuration"
    echo "Project name:         $PROJECT_NAME"
    if [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        echo "Mode:                 add-module (${MODULES[0]})"
    elif [[ "$MONOREPO_MODE" == true ]]; then
        echo "Mode:                 monorepo init"
        echo "Modules:              ${MODULES[*]}"
    else
        echo "Mode:                 single-project"
    fi
    echo "Language:             ${SELECTED_LANGUAGES[*]:-none}"
    echo "Services:             ${SELECTED_SERVICES[*]:-none}"
    echo "AI Profile:           $AI_PROFILE"
    echo "Primary Agent:        $AI_PRIMARY_AGENT"
    echo "Review Agent:         $AI_REVIEW_AGENT"
    echo "Installed agents:     $(agent_display_list "${AI_INSTALLED_AGENTS[@]}")"
    echo "Zed:                  $ZED_ENABLED"
    echo "Project Integration:  $GITHUB_ACTIONS_ENABLED"
    echo "Auto-Tag:             $AUTO_TAG_ENABLED"
    echo "Overwrite:            $OVERWRITE_ALL"
    echo ""

    if [[ "$SKIP_CONFIRM" != true ]] && check_tty_available; then
        if ! confirm "Proceed with setup?" "y"; then
            print_info "Setup cancelled"
            exit 0
        fi
    fi

    # Dry run mode
    if [[ "$DRY_RUN" == true ]]; then
        print_warning "Dry run mode - no files will be created"
        exit 0
    fi

    # Target directory is current directory
    TARGET_DIR=$(manifest_physical_root "$(pwd)") || { print_error "Unsafe project root"; exit 1; }

    # Load plugins
    print_section "Loading Plugins"
    load_selected_plugins

    source "${SCRIPT_DIR}/scripts/lib/manifest.sh"
    manifest_recording_start "$TARGET_DIR"

    # Execute plugin copies
    print_section "Copying Template Files"
    execute_plugin_copies "$TARGET_DIR"

    # Execute Dockerfile customizations
    execute_plugin_dockerfiles "$TARGET_DIR"

    # Execute post-copy processing
    print_section "Post-Processing"
    execute_plugin_post_copies "$TARGET_DIR"

    # Monorepo registry maintenance (#263). Decoupled from the plugin
    # pipeline so that add-module mode (which skips core plugin) still
    # writes modules.json + per-module CLAUDE.md.
    if [[ "$MONOREPO_MODE" == true ]] || [[ "$IS_ADD_MODULE_MODE" == true ]]; then
        print_info "Updating monorepo registry..."
        # Source core plugin once to expose the registry helpers — cheap and
        # avoids duplicating the implementation in setup.sh itself.
        unset_plugin_functions
        source "${TEMPLATES_DIR}/core/plugin.sh"
        core_seed_modules_json "$TARGET_DIR"
        core_write_per_module_claude_md "$TARGET_DIR"
        unset_plugin_functions
    fi

    # Replace placeholders
    replace_placeholders "$TARGET_DIR" "$PROJECT_NAME" "$AI_PROFILE" "$AI_PRIMARY_AGENT" \
        "$AI_REVIEW_AGENT" "$AI_PRIMARY_ID" "$AI_REVIEW_ID" "${AI_INSTALLED_AGENTS[*]}"

    # Update .gitignore
    update_gitignore "$TARGET_DIR"

    manifest_recording_stop
    manifest_recording_rehash
    if [[ "$IS_ADD_MODULE_MODE" != true ]]; then
        local scaffold_version scaffold_commit scaffold_opts
        scaffold_version=$(git -C "$SCRIPT_DIR" describe --tags --always 2>/dev/null || echo "${REMOTE_BRANCH:-develop}")
        scaffold_commit=$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || echo "")
        scaffold_opts=$(infer_scaffold_options "$TARGET_DIR" "$MONOREPO_MODE")
        declare -A scaffold_files=()
        local copied_path module_spec
        for copied_path in "${!MANIFEST_TRACKED[@]}"; do
            scaffold_files["$copied_path"]="${MANIFEST_TRACKED[$copied_path]}"
            if [[ "$MONOREPO_MODE" == true ]]; then
                for module_spec in "${MODULES[@]}"; do
                    [[ "$copied_path" != "${module_spec%%:*}/"* ]] || unset 'MANIFEST_TRACKED[$copied_path]'
                done
            fi
        done
        if ! manifest_write "$TARGET_DIR" "$scaffold_version" "$scaffold_commit" "$scaffold_opts"; then
            print_warning "Failed to write scaffold provenance; run --create-manifest to adopt exact distribution matches"
        fi
        if [[ "$MONOREPO_MODE" == true ]]; then
            local module module_opts
            for module in "${MODULES[@]}"; do
                module_opts=$(infer_scaffold_options "$TARGET_DIR/${module%%:*}" false "${module#*:}")
                # Keep each successful module helper in its own scope; seeds
                # never entered the finite copied-helper inventory.
                (manifest_recording_start "$TARGET_DIR/${module%%:*}"
                 manifest_recording_stop
                 for copied_path in "${!scaffold_files[@]}"; do
                     if [[ "$copied_path" == "${module%%:*}/"* ]]; then
                         MANIFEST_TRACKED["${copied_path#"${module%%:*}/"}"]="${scaffold_files[$copied_path]}"
                     fi
                 done
                 manifest_write "$TARGET_DIR/${module%%:*}" "$scaffold_version" "$scaffold_commit" "$module_opts")
            done
        fi
    fi

    # Setup GitHub repository
    print_section "GitHub Repository Setup"
    if check_tty_available; then
        if confirm "Setup GitHub repository (develop branch, labels)?" "y"; then
            setup_github_repository
            auto_commit "feat: add devcontainer configuration"
        fi
    fi

    # Completion message
    print_section "Setup Complete"
    print_success "Devcontainer environment created for: $PROJECT_NAME"
    echo ""
    if [[ "$IS_ADD_MODULE_MODE" == true ]] && [[ "${MISE_TOML_CHANGED:-false}" == true ]]; then
        echo "New runtimes were added to mise.toml. Install them with \`mise install\`"
        echo "inside the container (or rebuild the container)."
        echo ""
    fi
    echo "Next steps:"
    echo "  1. Open in VS Code: code ."
    echo "  2. Reopen in Container: F1 > Dev Containers: Reopen in Container"
    if [[ "$ZED_ENABLED" == true ]]; then
        echo ""
        echo "Or open in Zed:"
        echo "  1. zed ."
        echo "  2. Accept the \"Open in Container\" prompt"
        echo "     (or run \"Project: Open Remote\" from the command palette)"
        echo ""
        echo "  Zed notes: restart the container manually after editing"
        echo "  devcontainer.json, and do not run VS Code and Zed on the"
        echo "  same project at the same time."
    fi
    echo ""
    echo "AI workflow profile: $AI_PROFILE"
    echo "  Primary: $AI_PRIMARY_AGENT"
    echo "  Review:  $AI_REVIEW_AGENT"
    echo ""
    echo "Shared workflow source:"
    echo "  .tarnished/workflows/"
    echo ""
    echo "Available workflow steps:"
    echo "  issue     - Create a GitHub Issue"
    echo "  design    - Design architecture for a GitHub Issue"
    echo "  implement - Implement a GitHub Issue"
    echo "  review    - Independent review handoff"
    echo "  pr        - Create a Pull Request"
    echo ""
    echo "Claude workflow: /issue → /design → /implement → /review → /pr"
    # The shared .agents skills line only when an installed agent reads them;
    # each agent's invocation syntax is in its execution-<id>.md.
    local -a shared_readers=()
    local agent_id
    for agent_id in "${AI_INSTALLED_AGENTS[@]}"; do
        if [[ "$(agent_field "$agent_id" reads_shared)" == true ]]; then
            shared_readers+=("$agent_id")
        fi
    done
    if [[ ${#shared_readers[@]} -gt 0 ]]; then
        echo ".agents skills ($(agent_display_list "${shared_readers[@]}")): issue → design → implement → review → pr"
    fi
}

# Sourcing exposes helpers to private staging workers and focused tests.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
