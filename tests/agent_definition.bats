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
    assert_output $'claude\ncodex'
}

@test "accessors report both shipped rows" {
    _agents agent_optional_ids
    assert_output "codex"
    _agents agent_always_ids
    assert_output "claude"
    _agents agent_ids_json
    assert_output '["claude","codex"]'
    _agents agent_ids_text none
    assert_output "claude, codex, none"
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
}

@test "none and unknown ids are rejected" {
    _agents agent_is_known claude
    assert_success
    _agents agent_is_known none
    assert_failure
    _agents agent_is_known agy
    assert_failure
    _agents agent_is_known ""
    assert_failure
    _agents agent_field agy display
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
