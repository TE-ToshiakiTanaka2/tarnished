#!/bin/bash
# =============================================================================
# Antigravity CLI Setup Script
# =============================================================================
# This script installs Google's Antigravity CLI (`agy`) with the official
# installer into ~/.local/bin (no sudo). It is sourced by post.sh during
# devcontainer setup, after the Codex CLI block (when present) and before the
# Claude Code plugin block.
#
# Like every post.sh helper it runs under `set -e`: setup_agy always returns
# 0, logs [WARN] with a manual-recovery hint, and never calls sudo. It never
# executes `agy` itself (any run creates CLI state under ~/.gemini); presence
# is tested with `-x` / `command -v` only. The installer is bounded by
# `timeout` (with a forced-kill deadline) so an unreachable download or a
# hung installer cannot block container creation.
#
# Override the installer source (for example a mirror or a local copy)
# without editing this file: AGY_INSTALLER_URL=<url> (any curl/wget URL,
# including file://).
# =============================================================================

# Print the manual-recovery hint shown after every failure.
_agy_manual_hint() {
    echo "  Install manually later: curl -fsSL https://antigravity.google/cli/install.sh | bash"
}

# Print the authentication guidance (sign-in is never automated).
_agy_auth_guidance() {
    echo "  To authenticate, run: agy   (sign in with your Google account; in a container, open the"
    echo "                               printed URL and paste the code back)"
    echo "  Or use a Gemini API key: export GEMINI_API_KEY=<key> and set" \
        "\"modelProvider\": \"gemini\" in"
    echo "                           ~/.gemini/antigravity-cli/settings.json"
    echo "  Sign-in is not persisted across container rebuilds; sign in again after a rebuild."
}

# Install the Antigravity CLI when it is not already present.
# Usage: setup_agy        (no arguments; always returns 0)
setup_agy() {
    local bin_dir="${HOME}/.local/bin"
    local agy_bin="${bin_dir}/agy"
    local url="${AGY_INSTALLER_URL:-https://antigravity.google/cli/install.sh}"
    # Installer deadline: SIGTERM at install_timeout, SIGKILL after kill_after.
    # The _SETUP_AGY_* variables are a test seam only, not a user setting.
    local install_timeout="${_SETUP_AGY_INSTALL_TIMEOUT:-600}"
    local kill_after="${_SETUP_AGY_INSTALL_KILL_AFTER:-30}"
    local download_timeout=60

    echo "Setting up Antigravity CLI..."

    local existing=""
    if [[ -x "$agy_bin" ]]; then
        existing="$agy_bin"
    else
        existing="$(command -v agy 2>/dev/null || true)"
    fi
    if [[ -n "$existing" ]]; then
        echo "  - Antigravity CLI already installed: ${existing}"
        _agy_auth_guidance
        return 0
    fi

    local downloader=""
    if command -v curl &> /dev/null; then
        downloader="curl"
    elif command -v wget &> /dev/null; then
        downloader="wget"
    else
        echo "  [WARN] Neither curl nor wget found. Skipping Antigravity CLI installation."
        _agy_manual_hint
        return 0
    fi

    if ! command -v timeout &> /dev/null; then
        echo "  [WARN] timeout not found. Skipping Antigravity CLI installation."
        _agy_manual_hint
        return 0
    fi

    local installer=""
    if ! installer="$(mktemp 2>/dev/null)" || [[ -z "$installer" ]]; then
        echo "  [WARN] Could not create a temporary file for the Antigravity CLI installer."
        _agy_manual_hint
        return 0
    fi

    local downloaded=true
    if [[ "$downloader" == "curl" ]]; then
        curl -fsSL --max-time "$download_timeout" -o "$installer" "$url" \
            || downloaded=false
    else
        wget -q -T "$download_timeout" -O "$installer" "$url" || downloaded=false
    fi
    if [[ "$downloaded" != true ]] || [[ ! -s "$installer" ]]; then
        rm -f "$installer"
        echo "  [WARN] Could not download the Antigravity CLI installer from ${url}"
        _agy_manual_hint
        return 0
    fi

    echo "  - Installing Antigravity CLI..."
    local rc=0
    timeout --kill-after="$kill_after" "$install_timeout" bash "$installer" || rc=$?
    rm -f "$installer"
    if [[ "$rc" -eq 124 ]] || [[ "$rc" -eq 137 ]]; then
        echo "  [WARN] The Antigravity CLI installer did not finish within ${install_timeout}s" \
            "and was stopped (exit ${rc})"
        _agy_manual_hint
        return 0
    fi
    if [[ "$rc" -ne 0 ]]; then
        echo "  [WARN] The Antigravity CLI installer failed (exit ${rc})"
        _agy_manual_hint
        return 0
    fi

    if [[ ! -x "$agy_bin" ]]; then
        echo "  [WARN] agy was not found at ${agy_bin} after installation"
        _agy_manual_hint
        return 0
    fi

    echo "  - Antigravity CLI installed: ${agy_bin}"
    _agy_auth_guidance
    if [[ ":${PATH}:" != *":${bin_dir}:"* ]]; then
        echo "  ${bin_dir} is not on PATH in this shell; open a new terminal (the devcontainer"
        echo "  adds it through remoteEnv) or run: export PATH=\"\$PATH:${bin_dir}\""
    fi
    return 0
}
