#!/usr/bin/env bats

# #336: the Antigravity CLI (agy) flavor plugin. Assets, the devcontainer
# PATH overlay, post.sh block placement, the gitignore block, idempotency and
# manifest behaviour, both through the plugin functions and end-to-end
# through setup.sh.

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
SETUP_SH="${SCRIPT_DIR}/setup.sh"
AGY_PLUGIN="${SCRIPT_DIR}/templates/agy/plugin.sh"
AGY_MARKER="# Antigravity CLI (track workspace MCP config)"

setup() {
    SCRATCH="$(mktemp -d)"
    export SCRATCH
    # Every scaffold below runs with this HOME so ~/.gemini can be checked.
    export HOME="$SCRATCH/home"
    mkdir -p "$HOME"
}

teardown() {
    cd /
    case "${SCRATCH:-}" in
        /tmp/*) rm -rf "$SCRATCH" ;;
    esac
}

# _scaffold <args...>: run setup.sh in $SCRATCH/proj; output in $output.
_scaffold() {
    mkdir -p "$SCRATCH/proj"
    cd "$SCRATCH/proj"
    run bash "$SETUP_SH" "$@" -y proj
    assert_success
}

# _line_of <file> <exact line>: line number of the first exact match.
_line_of() {
    grep -nxF -- "$2" "$1" | head -n 1 | cut -d: -f1
}

# Assert the given exact lines appear in this order in <file>.
_assert_order() {
    local file="$1" previous=0 line n
    shift
    for line in "$@"; do
        n="$(_line_of "$file" "$line")"
        [[ -n "$n" ]] || { echo "missing: $line" >&2; return 1; }
        [[ "$n" -gt "$previous" ]] || { echo "out of order: $line" >&2; return 1; }
        previous="$n"
    done
}

@test "--agy scaffold installs the agy assets and no unshipped files" {
    _scaffold --lang rust --agy
    cmp "$SCRIPT_DIR/templates/agy/.agents/mcp_config.json" .agents/mcp_config.json
    cmp "$SCRIPT_DIR/templates/agy/.tarnished/review-agy.json" .tarnished/review-agy.json
    [[ -f AGENTS.md ]]
    cmp "$SCRIPT_DIR/templates/codex/.agents/skills/flow/references/execution-agy.md" \
        .agents/skills/flow/references/execution-agy.md
    [[ -x .devcontainer/scripts/setup_agy.sh ]]
    cmp "$SCRIPT_DIR/templates/agy/.devcontainer/scripts/setup_agy.sh" .devcontainer/scripts/setup_agy.sh
    [[ ! -e GEMINI.md && ! -e .agents/rules && ! -e .agents/workflows && ! -e .agents/agents ]]
    # Codex is not installed by --agy.
    [[ ! -e .codex && ! -e .devcontainer/scripts/setup_codex.sh ]]
    # Nothing is written under ~/.gemini during scaffolding.
    [[ ! -e "$HOME/.gemini" ]]
}

@test "--agy merges remoteEnv.PATH and keeps the other devcontainer keys" {
    _scaffold --lang rust
    jq -S 'del(.remoteEnv)' .devcontainer/devcontainer.json > "$SCRATCH/without.json"
    cd /
    rm -rf "$SCRATCH/proj"
    _scaffold --lang rust --agy
    run jq -r '.remoteEnv.PATH' .devcontainer/devcontainer.json
    assert_output '${containerEnv:PATH}:/home/vscode/.local/bin'
    jq -S 'del(.remoteEnv)' .devcontainer/devcontainer.json | cmp - "$SCRATCH/without.json"
}

@test "post.sh carries one agy block after Claude Code and before the plugin block" {
    _scaffold --lang rust --agy
    local post=.devcontainer/scripts/post.sh
    [[ "$(grep -cxF '# Antigravity CLI Setup' "$post")" -eq 1 ]]
    _assert_order "$post" "# mise Runtime Setup" "# Claude Code Setup" \
        "# Antigravity CLI Setup" "# Claude Code Plugin Setup"
    grep -qxF '    source "${SCRIPT_DIR}/setup_agy.sh"' "$post"
    bash -n "$post"
}

@test "--codex --agy orders mise, Claude Code, Codex, Antigravity, plugins" {
    _scaffold --lang rust --codex --agy
    local post=.devcontainer/scripts/post.sh
    _assert_order "$post" "# mise Runtime Setup" "# Claude Code Setup" "# Codex CLI Setup" \
        "# Antigravity CLI Setup" "# Claude Code Plugin Setup"
    [[ "$(grep -cxF '# Codex CLI Setup' "$post")" -eq 1 ]]
    [[ "$(grep -cxF '# Antigravity CLI Setup' "$post")" -eq 1 ]]
    bash -n "$post"
}

@test "godot added after scaffolding lands above the agy block" {
    _scaffold --lang rust --agy
    run bash -c 'source "$1/scripts/lib/common.sh"
        export OVERWRITE_ALL=true PROJECT_NAME=proj MONOREPO_MODE=false IS_ADD_MODULE_MODE=false
        source "$1/templates/languages/godot/plugin.sh"
        plugin_post_copy "$PWD"' _ "$SCRIPT_DIR"
    local post=.devcontainer/scripts/post.sh godot_marker
    godot_marker="$(sed -n 's/^GODOT_POSTSH_MARKER="\(.*\)"$/\1/p' \
        "$SCRIPT_DIR/templates/languages/godot/plugin.sh")"
    [[ -n "$godot_marker" ]]
    _assert_order "$post" "# Claude Code Setup" "$godot_marker" \
        "# Antigravity CLI Setup" "# Claude Code Plugin Setup"
    bash -n "$post"
}

@test ".gitignore re-includes .agents/mcp_config.json after the shared .agents block" {
    _scaffold --lang rust --agy
    git init -q .
    [[ "$(grep -cxF "$AGY_MARKER" .gitignore)" -eq 1 ]]
    _assert_order .gitignore "# Codex Agent Skills (track shared workflow skills)" ".agents/*" \
        "$AGY_MARKER" "!.agents/mcp_config.json"
    run git check-ignore -q .agents/mcp_config.json
    assert_failure
    run git check-ignore -q .agents/other
    assert_success
    run git check-ignore -q .agents/skills/flow/SKILL.md
    assert_failure
}

@test "the existing gitignore marker blocks are byte-identical with and without agy" {
    _scaffold --lang rust --codex
    cp .gitignore "$SCRATCH/codex.gitignore"
    cd /
    rm -rf "$SCRATCH/proj"
    _scaffold --lang rust --codex --agy
    # The agy run is the codex run plus the agy block, and nothing else.
    run diff "$SCRATCH/codex.gitignore" .gitignore
    assert_equal "$(grep "^[<>]" <<< "$output")" "$(printf "> %s\n> %s\n> " "$AGY_MARKER" "!.agents/mcp_config.json")"
}

@test "#339 .tarnished/review-agy.json is tracked by git in an --agy project" {
    _scaffold --lang rust --agy
    git init -q .
    run git check-ignore -q .tarnished/review-agy.json
    assert_failure
    # No gitignore block is added for it: .tarnished/ is tracked as it is.
    run grep -c "review-agy" .gitignore
    assert_output "0"
}

@test "#339 Claude-only and --codex scaffolds install no .tarnished/review-agy.json" {
    _scaffold --lang rust
    [[ ! -e .tarnished/review-agy.json ]]
    cd /
    rm -rf "$SCRATCH/proj"
    _scaffold --lang rust --codex
    [[ ! -e .tarnished/review-agy.json ]]
}

@test "manifest records agy ids and never hash-tracks .agents/mcp_config.json" {
    _scaffold --lang rust --primary agy --reviewer claude
    run jq -c '.scaffold_options | {primary_agent_id, review_agent_id, installed_agents}' \
        .tarnished-manifest.json
    assert_output '{"primary_agent_id":"agy","review_agent_id":"claude","installed_agents":["claude","agy"]}'
    run jq -e '.files | has(".agents/mcp_config.json")' .tarnished-manifest.json
    assert_failure
    run jq -e '.files | has(".tarnished/review-agy.json")' .tarnished-manifest.json
    assert_failure
    run jq -e '.files | has(".devcontainer/scripts/setup_agy.sh")' .tarnished-manifest.json
    assert_success
}

# --- Plugin functions directly ----------------------------------------------

_plugin_env() {
    source "${SCRIPT_DIR}/scripts/lib/common.sh"
    export PROJECT_NAME="testproj" MONOREPO_MODE=false IS_ADD_MODULE_MODE=false
    export OVERWRITE_ALL=true skip_confirm=true
    T="$SCRATCH/target"
    mkdir -p "$T/.devcontainer/scripts"
    echo '{"name":"x","customizations":{"vscode":{"extensions":["a"]}}}' > "$T/.devcontainer/devcontainer.json"
    printf '#!/bin/bash\nset -e\n' > "$T/.devcontainer/scripts/post.sh"
    # shellcheck disable=SC1090
    source "$AGY_PLUGIN"
}

@test "plugin_name and plugin_description" {
    _plugin_env
    assert_equal "$(plugin_name)" "agy"
    assert_equal "$(plugin_description)" "Antigravity CLI integration for primary or review workflows"
}

@test "a second plugin_post_copy leaves post.sh, .gitignore and devcontainer.json byte-identical" {
    _plugin_env
    plugin_copy "$T" > /dev/null
    plugin_post_copy "$T" > /dev/null
    local f
    for f in .devcontainer/scripts/post.sh .gitignore .devcontainer/devcontainer.json; do
        cp "$T/$f" "$SCRATCH/first.$(basename "$f")"
    done
    plugin_copy "$T" > /dev/null
    plugin_post_copy "$T" > /dev/null
    for f in .devcontainer/scripts/post.sh .gitignore .devcontainer/devcontainer.json; do
        cmp "$SCRATCH/first.$(basename "$f")" "$T/$f"
    done
}

@test "without the plugin marker the agy block is appended at the end of post.sh" {
    _plugin_env
    plugin_post_copy "$T" > /dev/null
    [[ "$(tail -n 4 "$T/.devcontainer/scripts/post.sh" | head -n 1)" == 'if [[ -f "${SCRIPT_DIR}/setup_agy.sh" ]]; then' ]]
    [[ "$(grep -cxF '# Antigravity CLI Setup' "$T/.devcontainer/scripts/post.sh")" -eq 1 ]]
}

@test "without devcontainer.json the overlay merge is skipped" {
    _plugin_env
    rm "$T/.devcontainer/devcontainer.json"
    run plugin_post_copy "$T"
    assert_success
    [[ ! -e "$T/.devcontainer/devcontainer.json" ]]
}

@test "plugin_copy records the agy files through copy_with_confirm" {
    _plugin_env
    manifest_recording_start "$T"
    plugin_copy "$T" > /dev/null 2>&1
    manifest_recording_stop
    [[ -f "$T/.agents/mcp_config.json" ]]
    # mcp_config.json is refresh-managed: it is excluded from tracking.
    [[ -z "${MANIFEST_TRACKED[.agents/mcp_config.json]:-}" ]]
    cmp "$SCRIPT_DIR/templates/agy/.tarnished/review-agy.json" "$T/.tarnished/review-agy.json"
    [[ -z "${MANIFEST_TRACKED[.tarnished/review-agy.json]:-}" ]]
}
