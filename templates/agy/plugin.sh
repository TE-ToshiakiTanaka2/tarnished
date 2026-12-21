#!/bin/bash
# =============================================================================
# Template Plugin: agy
# This file is meant to be sourced by setup.sh, not executed directly.
# =============================================================================
# This plugin provides Google Antigravity CLI (`agy`) integration including:
# - Shared agent assets (AGENTS.md, .agents/skills) through the common.sh
#   install_shared_agent_assets helper (agy reads them; #335)
# - Workspace MCP configuration (.agents/mcp_config.json, context7)
# - External-review model and reasoning effort (.tarnished/review-agy.json),
#   read by .claude/scripts/review-agy.sh for review runs only (#339)
# - Antigravity CLI installation script for post-creation setup (official
#   installer into ~/.local/bin; no sudo, no devcontainer feature)
# - A devcontainer overlay that puts ~/.local/bin on PATH (remoteEnv)
#
# Authentication is guidance only: nothing is written under ~/.gemini and no
# credential volume is added (#336).
# =============================================================================

# Get the directory where this plugin is located
PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# =============================================================================
# Required Functions
# =============================================================================

# Return plugin identifier
plugin_name() {
    echo "agy"
}

# Return plugin description
plugin_description() {
    echo "Antigravity CLI integration for primary or review workflows"
}

# =============================================================================
# Hook Functions
# =============================================================================

# Copy Antigravity-specific template files to target directory
plugin_copy() {
    local target_dir="$1"

    print_info "Copying Antigravity CLI template files..."

    # Workspace MCP configuration (agy-owned project file)
    if [[ -f "${PLUGIN_DIR}/.agents/mcp_config.json" ]]; then
        mkdir -p "${target_dir}/.agents"
        copy_with_confirm "${PLUGIN_DIR}/.agents/mcp_config.json" \
            "${target_dir}/.agents/mcp_config.json"
    fi

    # External-review model and reasoning effort (agy-owned project file;
    # .tarnished/ is tracked, so no gitignore block is needed; #339)
    if [[ -f "${PLUGIN_DIR}/.tarnished/review-agy.json" ]]; then
        mkdir -p "${target_dir}/.tarnished"
        copy_with_confirm "${PLUGIN_DIR}/.tarnished/review-agy.json" \
            "${target_dir}/.tarnished/review-agy.json"
    fi

    # Shared agent assets (AGENTS.md + .agents/skills): installed by the
    # common.sh helper for every agent that reads them, once per run (#335).
    install_shared_agent_assets "$target_dir" agy "${PLUGIN_DIR}/.."

    print_success "Antigravity CLI template files copied"
}

# Post-copy processing - install script, PATH overlay, post.sh block, gitignore
plugin_post_copy() {
    local target_dir="$1"

    # -------------------------------------------------------------------------
    # Antigravity CLI Installation Script
    # -------------------------------------------------------------------------

    if [[ -d "${PLUGIN_DIR}/.devcontainer/scripts" ]]; then
        mkdir -p "${target_dir}/.devcontainer/scripts"
        local script script_name
        for script in "${PLUGIN_DIR}/.devcontainer/scripts"/*.sh; do
            if [[ -f "$script" ]]; then
                script_name=$(basename "$script")
                copy_with_confirm "$script" "${target_dir}/.devcontainer/scripts/${script_name}"
            fi
        done
        make_scripts_executable "${target_dir}/.devcontainer/scripts"
    fi

    # -------------------------------------------------------------------------
    # devcontainer.json overlay: ~/.local/bin on PATH (remoteEnv)
    # -------------------------------------------------------------------------

    local target_devcontainer="${target_dir}/.devcontainer/devcontainer.json"
    local plugin_devcontainer="${PLUGIN_DIR}/.devcontainer/devcontainer.json"

    if [[ -f "$plugin_devcontainer" ]] && [[ -f "$target_devcontainer" ]]; then
        print_info "Merging Antigravity CLI devcontainer settings..."
        local temp_file="${target_dir}/.devcontainer/devcontainer.json.tmp"

        merge_devcontainer_json "$target_devcontainer" "$plugin_devcontainer" "$temp_file"
        mv "$temp_file" "$target_devcontainer"

        print_success "Antigravity CLI devcontainer settings merged"
    fi

    # -------------------------------------------------------------------------
    # post.sh integration
    # -------------------------------------------------------------------------

    # Inserted above the Claude Code plugin block, after the Codex CLI block
    # when Codex is installed (its plugin runs first), so the agent CLI blocks
    # keep definition order (#325, #336).
    local post_sh="${target_dir}/.devcontainer/scripts/post.sh"
    local agy_marker
    agy_marker="$(agent_postsh_marker agy)"

    if [[ -f "$post_sh" ]] && ! grep -qxF "$agy_marker" "$post_sh"; then
        print_info "Integrating Antigravity CLI setup into post.sh..."
        post_sh_add_block "$post_sh" "$agy_marker" "# Claude Code Plugin Setup" << 'EOF'
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/setup_agy.sh" ]]; then
    source "${SCRIPT_DIR}/setup_agy.sh"
    setup_agy
fi
EOF
        print_success "Antigravity CLI setup integrated into post.sh"
    fi

    # -------------------------------------------------------------------------
    # .gitignore Updates
    # -------------------------------------------------------------------------

    # The shared .agents block first, so the re-include below comes after
    # `.agents/*` (the last matching pattern wins).
    ensure_shared_agent_gitignore "$target_dir" agy

    local gitignore="${target_dir}/.gitignore"
    touch "$gitignore"

    if ! grep -q "^# Antigravity CLI (track workspace MCP config)$" "$gitignore" 2>/dev/null; then
        {
            echo ""
            echo "# Antigravity CLI (track workspace MCP config)"
            echo "!.agents/mcp_config.json"
        } >> "$gitignore"
    fi
}
