#!/usr/bin/env bats

# FR-1 (#335): one agent definition. Accessor shape, and the parity checks
# for every copy of agent knowledge that cannot source scripts/lib/agents.sh.

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

_agents() {
    run bash -c 'source "$1/scripts/lib/common.sh"; shift; "$@"' _ "$SCRIPT_DIR" "$@"
}

@test "common.sh exposes the agent accessors and tolerates double sourcing" {
    run bash -c 'set -e; source "$1/scripts/lib/common.sh"; source "$1/scripts/lib/agents.sh";
        source "$1/scripts/lib/common.sh"; agent_ids' _ "$SCRIPT_DIR"
    assert_success
    assert_output $'claude\ncodex\nagy'
}

@test "accessors report every shipped row" {
    _agents agent_optional_ids
    assert_output $'codex\nagy'
    _agents agent_always_ids
    assert_output "claude"
    _agents agent_ids_json
    assert_output '["claude","codex","agy"]'
    _agents agent_ids_text none
    assert_output "claude, codex, agy, none"
    _agents agent_field claude display
    assert_output "Claude Code"
    _agents agent_field codex display
    assert_output "Codex CLI"
    _agents agent_field codex command
    assert_output "codex"
    _agents agent_field claude reads_shared
    assert_output "false"
    _agents agent_field codex reads_shared
    assert_output "true"
    _agents agent_field claude destinations
    assert_output ""
    _agents agent_field codex destinations
    assert_output ".codex/config.toml"
    _agents agent_field agy display
    assert_output "Antigravity CLI"
    _agents agent_field agy command
    assert_output "agy"
    _agents agent_field agy install
    assert_output "optional"
    _agents agent_field agy reads_shared
    assert_output "true"
    _agents agent_field agy destinations
    assert_output ".agents/mcp_config.json,.tarnished/review-agy.json"
}

@test "post.sh markers are derived from the display names" {
    _agents agent_postsh_marker codex
    assert_output "# Codex CLI Setup"
    _agents agent_postsh_marker agy
    assert_output "# Antigravity CLI Setup"
    _agents agent_postsh_marker claude
    assert_output "# Claude Code Setup"
    _agents agent_postsh_marker gemini
    assert_failure
    _agents agent_optional_postsh_markers
    assert_output $'# Codex CLI Setup\n# Antigravity CLI Setup'
}

@test "none and unknown ids are rejected" {
    _agents agent_is_known claude
    assert_success
    _agents agent_is_known none
    assert_failure
    _agents agent_is_known gemini
    assert_failure
    _agents agent_is_known ""
    assert_failure
    _agents agent_field gemini display
    assert_failure
    _agents agent_field codex colour
    assert_failure
}

@test "every definition row is well formed" {
    run bash -c '
        source "$1/scripts/lib/common.sh"
        for record in "${AGENT_DEFINITIONS[@]}"; do
            IFS="|" read -r id display command install reads_shared destinations <<< "$record"
            [[ "$id" =~ ^[a-z][a-z0-9-]*$ && "$id" != none ]] || { echo "bad id $id"; exit 1; }
            [[ -n "$display" && -n "$command" ]] || { echo "empty field in $id"; exit 1; }
            [[ "$install" == always || "$install" == optional ]] || { echo "install $id"; exit 1; }
            [[ "$reads_shared" == true || "$reads_shared" == false ]] || { echo "shared $id"; exit 1; }
        done
        [[ "$(agent_ids | sort | uniq -d)" == "" ]] || { echo duplicate; exit 1; }' _ "$SCRIPT_DIR"
    assert_success
}

# --- Shared agent asset helpers (FR-6) ----------------------------------------

@test "install_shared_agent_assets copies once per run and only for reading agents" {
    local scratch
    scratch="$(mktemp -d)"
    run bash -c '
        source "$1/scripts/lib/common.sh"
        SKIP_CONFIRM=true OVERWRITE_ALL=true
        target="$2"
        install_shared_agent_assets "$target" claude "$1/templates" > /dev/null
        [[ ! -e "$target/AGENTS.md" && ! -e "$target/.agents" ]] || { echo "claude copied"; exit 1; }
        install_shared_agent_assets "$target" codex "$1/templates" > /dev/null
        [[ -f "$target/AGENTS.md" && -f "$target/.agents/skills/flow/SKILL.md" ]] || { echo missing; exit 1; }
        diff -r "$1/templates/codex/.agents/skills" "$target/.agents/skills" || exit 1
        rm -rf "$target/AGENTS.md" "$target/.agents"
        install_shared_agent_assets "$target" codex "$1/templates"
        [[ ! -e "$target/AGENTS.md" && ! -e "$target/.agents" ]] || { echo "second copy"; exit 1; }
        echo guarded' _ "$SCRIPT_DIR" "$scratch"
    assert_success
    assert_output "guarded"
    rm -rf "$scratch"
}

@test "install_shared_agent_assets warns and returns 0 when the source is missing" {
    local scratch
    scratch="$(mktemp -d)"
    run bash -c 'source "$1/scripts/lib/common.sh"
        install_shared_agent_assets "$2/target" codex "$2/no-templates"; echo "rc=$?"' \
        _ "$SCRIPT_DIR" "$scratch"
    assert_output --partial "shared agent assets not found under $scratch/no-templates; skipping AGENTS.md/.agents/skills"
    assert_output --partial "rc=0"
    rm -rf "$scratch"
}

@test "ensure_shared_agent_gitignore appends the unchanged marker block once" {
    local scratch
    scratch="$(mktemp -d)"
    printf '# user\nnode_modules/' > "$scratch/.gitignore"
    run bash -c 'source "$1/scripts/lib/common.sh"
        ensure_shared_agent_gitignore "$2" claude
        ensure_shared_agent_gitignore "$2" codex
        ensure_shared_agent_gitignore "$2" codex' _ "$SCRIPT_DIR" "$scratch"
    assert_success
    run cat "$scratch/.gitignore"
    assert_output "$(printf '# user\nnode_modules/\n\n# Codex Agent Skills (track shared workflow skills)\n.agents/*\n!.agents/skills/\n!.agents/skills/**')"
    rm -rf "$scratch"
}

# --- FR-1 parity: copies of agent knowledge that cannot source agents.sh ------

_definition_block() {
    sed -n '/^# >>> agent definition >>>$/,/^# <<< agent definition <<<$/p' "$1"
}

@test "refresh-assets.sh carries a byte-identical copy of the definition block" {
    local reference copy
    reference="$(_definition_block "${SCRIPT_DIR}/scripts/lib/agents.sh")"
    [[ -n "$reference" ]]
    for copy in templates/core/.devcontainer/scripts/refresh-assets.sh \
        .devcontainer/scripts/refresh-assets.sh; do
        if [[ "$(_definition_block "${SCRIPT_DIR}/$copy")" != "$reference" ]]; then
            echo "definition block differs in $copy" >&2
            return 1
        fi
    done
}

@test "every agent destination has a template source and a derived updater row" {
    # #336: agent destinations are appended in updater code (not default
    # refresh.json rows), as templates/<id>/<dst> -> <dst>.
    run bash -c '
        source "$1/scripts/lib/common.sh"
        updater="$1/templates/core/.devcontainer/scripts/refresh-assets.sh"
        rows=$(bash -c "source <(sed -n \"/^# >>> agent definition >>>\$/,/^# <<< agent definition <<<\$/p;/^agent_def_field() {\$/,/^}\$/p;/^agent_destination_rows() {\$/,/^}\$/p\" \"\$1\"); agent_destination_rows" _ "$updater")
        [[ -n "$rows" ]] || { echo "no rows"; exit 1; }
        while IFS= read -r id; do
            IFS="," read -r -a dsts <<< "$(agent_field "$id" destinations)"
            for dst in "${dsts[@]}" ; do
                [[ -n "$dst" ]] || continue
                [[ -e "$1/templates/$id/$dst" ]] || { echo "missing source templates/$id/$dst"; exit 1; }
                jq -e --arg s "templates/$id/$dst" --arg d "$dst" \
                    "any(.[]; .src == \$s and .dst == \$d)" <<< "$rows" >/dev/null ||
                    { echo "no derived row for $dst"; exit 1; }
            done
        done < <(agent_ids)
    ' _ "$SCRIPT_DIR"
    assert_success
}

@test "every shared destination is a default refresh catalog dst" {
    run bash -c '
        source "$1/scripts/lib/common.sh"
        catalog="$1/templates/agent-workflows/.tarnished/refresh.json"
        for dst in "${SHARED_AGENT_DESTINATIONS[@]}"; do
            jq -e --arg d "$dst" "any(.managed_paths[]; .dst == \$d)" "$catalog" >/dev/null ||
                { echo "missing $dst"; exit 1; }
        done' _ "$SCRIPT_DIR"
    assert_success
}

@test "every optional agent ships templates/<id>/plugin.sh with plugin_name = id" {
    run bash -c '
        source "$1/scripts/lib/common.sh"
        while IFS= read -r id; do
            plugin="$1/templates/$id/plugin.sh"
            [[ -f "$plugin" ]] || { echo "missing $plugin"; exit 1; }
            name=$(bash -c "source \"\$1\"; plugin_name" _ "$plugin")
            [[ "$name" == "$id" ]] || { echo "plugin_name $name != $id"; exit 1; }
        done < <(agent_optional_ids)' _ "$SCRIPT_DIR"
    assert_success
}
# --- Role-rule parity (FR-6, design §Data Flow 7) -----------------------------

_role_rule_span() {
    sed -n '/^<!-- role-rule:start -->$/,/^<!-- role-rule:end -->$/p' "$1"
}

@test "the canonical role rule is byte-identical in its verbatim homes" {
    local reference file
    reference="$(_role_rule_span "${SCRIPT_DIR}/templates/codex/AGENTS.md")"
    [[ -n "$reference" ]]
    for file in templates/codex/.agents/skills/flow/references/execution.md \
        templates/agent-workflows/.tarnished/workflows/README.md; do
        if [[ "$(_role_rule_span "${SCRIPT_DIR}/$file")" != "$reference" ]]; then
            echo "role rule differs in $file" >&2
            return 1
        fi
    done
}

@test "every reviewer-table id in review/SKILL.md is a known agent" {
    local skill="${SCRIPT_DIR}/templates/claude/.claude/skills/review/SKILL.md" ids
    ids="$(sed -n '/^### Phase 2: Resolve the Reviewer$/,/^### Phase 3A/p' "$skill" |
        sed -n 's/^| `\([a-z][a-z0-9-]*\)` |.*/\1/p')"
    [[ -n "$ids" ]]
    run bash -c 'source "$1/scripts/lib/common.sh"; shift
        for id in "$@"; do agent_is_known "$id" || { echo "unknown reviewer $id"; exit 1; }; done' \
        _ "$SCRIPT_DIR" $ids
    assert_success
}
