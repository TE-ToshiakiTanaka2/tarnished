#!/usr/bin/env bats

# #335: agent selection. Resolver matrix (design §Data Flow 1-2), the
# legacy/options mappers and the ai_profile consistency rule (§Data Flow 3).

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
SETUP_SH="${SCRIPT_DIR}/setup.sh"

# Expected selection JSON per row of design §Data Flow 2.
ROW1='{"primary":"claude","review":"none","installed":["claude"],"ai_profile":"claude-main","codex_enabled":false,"primary_display":"Claude Code","review_display":"Manual review","dual":false}'
ROW2='{"primary":"claude","review":"codex","installed":["claude","codex"],"ai_profile":"claude-main","codex_enabled":true,"primary_display":"Claude Code","review_display":"Codex CLI","dual":false}'
ROW3='{"primary":"claude","review":"none","installed":["claude","codex"],"ai_profile":"claude-main","codex_enabled":true,"primary_display":"Claude Code","review_display":"Manual review","dual":false}'
ROW4='{"primary":"codex","review":"claude","installed":["claude","codex"],"ai_profile":"codex-main","codex_enabled":true,"primary_display":"Codex CLI","review_display":"Claude Code","dual":false}'
ROW5='{"primary":"codex","review":"none","installed":["claude","codex"],"ai_profile":"codex-main","codex_enabled":true,"primary_display":"Codex CLI","review_display":"Manual review","dual":false}'
ROW6='{"primary":"claude","review":"none","installed":["claude","codex"],"ai_profile":"dual","codex_enabled":true,"primary_display":"Claude Code + Codex CLI","review_display":"Cross-agent review","dual":true}'

# _lib <function> <args...>: run an agents.sh function with common.sh loaded.
_lib() {
    run bash -c 'source "$1/scripts/lib/common.sh"; shift; "$@"' _ "$SCRIPT_DIR" "$@"
}

# _assert_json_equal <expected> <actual>: order-insensitive object compare.
_assert_json_equal() {
    local expected actual
    expected="$(jq -cS . <<< "$1")"
    actual="$(jq -cS . <<< "$2")"
    if [[ "$expected" != "$actual" ]]; then
        echo "expected: $expected" >&2
        echo "actual:   $actual" >&2
        return 1
    fi
}

# _resolves_to <expected_json> <resolver args...>
_resolves_to() {
    local expected="$1"
    shift
    _lib agent_selection_resolve "$@"
    assert_success
    _assert_json_equal "$expected" "$output"
}

# _options_json <selection_json> [ai_profile]: project a selection into the
# identifier keys of a profile/scaffold_options object.
_options_json() {
    jq -c '{ai_profile, primary_agent_id: .primary, review_agent_id: .review,
        installed_agents: .installed}' <<< "$1"
}

@test "row 1: no flags, --ai-profile claude-main, --primary claude, --reviewer none" {
    _resolves_to "$ROW1"
    _resolves_to "$ROW1" --ai-profile claude-main
    _resolves_to "$ROW1" --primary claude
    _resolves_to "$ROW1" --reviewer none
    _resolves_to "$ROW1" --primary claude --reviewer none
}

@test "row 2: --codex and its equivalents" {
    _resolves_to "$ROW2" --install codex
    _resolves_to "$ROW2" --ai-profile claude-main --install codex
    _resolves_to "$ROW2" --primary claude --reviewer codex
    _resolves_to "$ROW2" --reviewer codex
    _resolves_to "$ROW2" --ai-profile claude-main --reviewer codex
}

@test "row 3: --codex --reviewer none" {
    _resolves_to "$ROW3" --install codex --reviewer none
}

@test "row 4: --ai-profile codex-main and its equivalents" {
    _resolves_to "$ROW4" --ai-profile codex-main
    _resolves_to "$ROW4" --ai-profile codex-main --install codex
    _resolves_to "$ROW4" --primary codex
    _resolves_to "$ROW4" --primary codex --reviewer claude
    _resolves_to "$ROW4" --primary codex --install codex
}

@test "row 5: --primary codex --reviewer none" {
    _resolves_to "$ROW5" --primary codex --reviewer none
}

@test "row 6: --ai-profile dual with or without --codex" {
    _resolves_to "$ROW6" --ai-profile dual
    _resolves_to "$ROW6" --ai-profile dual --install codex
}

@test "resolver errors use the documented texts" {
    _lib agent_selection_resolve --primary none
    assert_failure
    assert_output --partial "Unknown agent 'none' for --primary (valid: claude, codex, agy)"
    _lib agent_selection_resolve --primary gemini
    assert_failure
    assert_output --partial "Unknown agent 'gemini' for --primary (valid: claude, codex, agy)"
    _lib agent_selection_resolve --reviewer bogus
    assert_failure
    assert_output --partial "Unknown agent 'bogus' for --reviewer (valid: claude, codex, agy, none)"
    _lib agent_selection_resolve --primary claude --reviewer claude
    assert_failure
    assert_output --partial "--primary and --reviewer name the same agent 'claude'; choose a different reviewer or --reviewer none"
    _lib agent_selection_resolve --primary codex --reviewer codex
    assert_failure
    assert_output --partial "name the same agent 'codex'"
    _lib agent_selection_resolve --ai-profile codex-main --reviewer none
    assert_failure
    assert_output --partial "--ai-profile codex-main implies primary 'codex' and reviewer 'claude'; remove --primary/--reviewer or make them agree"
    _lib agent_selection_resolve --ai-profile codex-main --primary claude
    assert_failure
    assert_output --partial "--ai-profile codex-main implies primary 'codex'"
    _lib agent_selection_resolve --ai-profile claude-main --primary codex
    assert_failure
    assert_output --partial "--ai-profile claude-main implies primary 'claude' and reviewer 'codex'"
    _lib agent_selection_resolve --ai-profile dual --primary claude
    assert_failure
    assert_output --partial "dual is a legacy profile and cannot be combined with --primary/--reviewer"
    _lib agent_selection_resolve --ai-profile dual --reviewer none
    assert_failure
    assert_output --partial "dual is a legacy profile"
    _lib agent_selection_resolve --ai-profile solo
    assert_failure
    assert_output --partial "Unknown --ai-profile 'solo' (expected: claude-main, codex-main, dual)"
}

@test "default reviewer: first installed agent in definition order other than the primary" {
    _lib agent_selection_resolve --primary claude --install codex
    assert_success
    [[ "$(jq -r .review <<< "$output")" == codex ]]
    _lib agent_selection_resolve --primary codex
    assert_success
    [[ "$(jq -r .review <<< "$output")" == claude ]]
    _lib agent_selection_resolve
    assert_success
    [[ "$(jq -r .review <<< "$output")" == none ]]
}

@test "from_legacy reproduces the pre-#335 mapping" {
    _lib agent_selection_from_legacy claude-main false
    _assert_json_equal "$ROW1" "$output"
    _lib agent_selection_from_legacy claude-main true
    _assert_json_equal "$ROW2" "$output"
    _lib agent_selection_from_legacy codex-main false
    _assert_json_equal "$ROW4" "$output"
    _lib agent_selection_from_legacy codex-main true
    _assert_json_equal "$ROW4" "$output"
    _lib agent_selection_from_legacy dual false
    _assert_json_equal "$ROW6" "$output"
    _lib agent_selection_from_legacy unknown-profile false
    _assert_json_equal "$ROW1" "$output"
}

@test "from_options: every row round-trips from its projected identifier keys" {
    local row
    for row in "$ROW1" "$ROW2" "$ROW3" "$ROW4" "$ROW5" "$ROW6"; do
        _lib agent_selection_from_options "$(_options_json "$row")"
        assert_success
        _assert_json_equal "$row" "$output"
    done
}

@test "from_options: rows 3 and 6 carry equal ids and differ only by ai_profile" {
    local ids='"primary_agent_id":"claude","review_agent_id":"none","installed_agents":["claude","codex"]'
    _lib agent_selection_from_options "{\"ai_profile\":\"dual\",$ids}"
    assert_success
    _assert_json_equal "$ROW6" "$output"
    _lib agent_selection_from_options "{\"ai_profile\":\"claude-main\",$ids}"
    assert_success
    _assert_json_equal "$ROW3" "$output"
}

@test "from_options: legacy shapes use the legacy keys and the codex evidence" {
    _lib agent_selection_from_options '{"ai_profile":"claude-main","codex_enabled":true}'
    _assert_json_equal "$ROW2" "$output"
    _lib agent_selection_from_options '{"ai_profile":"claude-main","primary_agent":"Claude Code"}' true
    _assert_json_equal "$ROW2" "$output"
    _lib agent_selection_from_options '{"ai_profile":"claude-main"}' false
    _assert_json_equal "$ROW1" "$output"
    _lib agent_selection_from_options '{"ai_profile":"codex-main","codex_enabled":false}'
    _assert_json_equal "$ROW4" "$output"
    _lib agent_selection_from_options '{"ai_profile":"dual"}'
    _assert_json_equal "$ROW6" "$output"
    _lib agent_selection_from_options '{}'
    _assert_json_equal "$ROW1" "$output"
}

@test "from_options: unrendered placeholders count as absent" {
    _lib agent_selection_from_options '{"ai_profile":"{{AI_PROFILE}}","primary_agent_id":"{{AI_PRIMARY_AGENT_ID}}","review_agent_id":"{{AI_REVIEW_AGENT_ID}}","installed_agents":["{{AI_INSTALLED_AGENTS}}"]}' false
    assert_success
    _assert_json_equal "$ROW1" "$output"
}

@test "from_options: invalid identifier keys return 1" {
    local bad
    for bad in \
        '{"primary_agent_id":"gemini","review_agent_id":"none","installed_agents":["claude"]}' \
        '{"primary_agent_id":"claude","review_agent_id":"none","installed_agents":"claude"}' \
        '{"primary_agent_id":"claude","review_agent_id":"none","installed_agents":["claude","claude"]}' \
        '{"primary_agent_id":"codex","review_agent_id":"codex","installed_agents":["claude","codex"]}' \
        '{"primary_agent_id":"codex","review_agent_id":"none","installed_agents":["claude"]}' \
        '{"primary_agent_id":"codex","review_agent_id":"none","installed_agents":["codex"]}' \
        '{"primary_agent_id":"claude"}' \
        '{"primary_agent_id":"claude","review_agent_id":"none"}' \
        '[]'; do
        _lib agent_selection_from_options "$bad"
        assert_failure
    done
}

@test "from_options: ai_profile consistency" {
    # dual with row-2 or row-4 ids
    _lib agent_selection_from_options '{"ai_profile":"dual","primary_agent_id":"claude","review_agent_id":"codex","installed_agents":["claude","codex"]}'
    assert_failure
    _lib agent_selection_from_options '{"ai_profile":"dual","primary_agent_id":"codex","review_agent_id":"claude","installed_agents":["claude","codex"]}'
    assert_failure
    # codex-main with primary claude, claude-main with primary codex
    _lib agent_selection_from_options '{"ai_profile":"codex-main","primary_agent_id":"claude","review_agent_id":"none","installed_agents":["claude"]}'
    assert_failure
    _lib agent_selection_from_options '{"ai_profile":"claude-main","primary_agent_id":"codex","review_agent_id":"claude","installed_agents":["claude","codex"]}'
    assert_failure
    # absent ai_profile derives the projection
    _lib agent_selection_from_options '{"primary_agent_id":"codex","review_agent_id":"none","installed_agents":["claude","codex"]}'
    assert_success
    _assert_json_equal "$ROW5" "$output"
}

@test "from_options: identifier keys win over codex_enabled and display strings" {
    _lib agent_selection_from_options '{"ai_profile":"claude-main","codex_enabled":false,"review_agent":"Codex CLI","primary_agent_id":"claude","review_agent_id":"none","installed_agents":["claude","codex"]}'
    assert_success
    _assert_json_equal "$ROW3" "$output"
}

# --- Profile template and placeholder rendering (Step 3) ----------------------

PROFILE_TEMPLATE="${SCRIPT_DIR}/templates/agent-workflows/.tarnished/agent-profile.json"

# _render_profile <dir> <replace_placeholders args after project name...>
_render_profile() {
    local dir="$1"
    shift
    mkdir -p "$dir/.tarnished"
    cp "$PROFILE_TEMPLATE" "$dir/.tarnished/agent-profile.json"
    run bash -c 'source "$1/scripts/lib/common.sh"; dir="$2"; shift 2;
        replace_placeholders "$dir" proj "$@"' _ "$SCRIPT_DIR" "$dir" "$@"
}

@test "unrendered profile template is valid JSON with the identifier placeholders" {
    run jq -c '[.primary_agent_id, .review_agent_id, .installed_agents]' "$PROFILE_TEMPLATE"
    assert_success
    assert_output '["{{AI_PRIMARY_AGENT_ID}}","{{AI_REVIEW_AGENT_ID}}",["{{AI_INSTALLED_AGENTS}}"]]'
}

@test "rendered profile carries each row's documented values" {
    local scratch row installed
    scratch="$(mktemp -d)"
    for row in "$ROW1" "$ROW2" "$ROW3" "$ROW4" "$ROW5" "$ROW6"; do
        installed="$(jq -r '.installed | join(" ")' <<< "$row")"
        _render_profile "$scratch/p" "$(jq -r .ai_profile <<< "$row")" \
            "$(jq -r .primary_display <<< "$row")" "$(jq -r .review_display <<< "$row")" \
            "$(jq -r .primary <<< "$row")" "$(jq -r .review <<< "$row")" "$installed"
        assert_success
        run jq -c '{ai_profile, primary_agent, review_agent, primary_agent_id,
            review_agent_id, installed_agents}' "$scratch/p/.tarnished/agent-profile.json"
        assert_success
        assert_output "$(jq -c '{ai_profile, primary_agent: .primary_display,
            review_agent: .review_display, primary_agent_id: .primary,
            review_agent_id: .review, installed_agents: .installed}' <<< "$row")"
        rm -rf "$scratch/p"
    done
    _render_profile "$scratch/q" claude-main "Claude Code" "Codex CLI" claude codex "claude codex"
    assert_success
    run grep -cxF '  "installed_agents": ["claude", "codex"],' "$scratch/q/.tarnished/agent-profile.json"
    assert_output "1"
    rm -rf "$scratch"
}

@test "five-argument replace_placeholders keeps legacy rendering plus default ids" {
    local scratch
    scratch="$(mktemp -d)"
    _render_profile "$scratch" codex-main "Codex CLI" "Claude Code"
    assert_success
    run jq -c '[.ai_profile, .primary_agent, .review_agent, .primary_agent_id,
        .review_agent_id, .installed_agents]' "$scratch/.tarnished/agent-profile.json"
    assert_output '["codex-main","Codex CLI","Claude Code","claude","none",["claude"]]'
    rm -rf "$scratch"
}

@test "replace_placeholders fails closed on an invalid agent id" {
    local scratch bad
    scratch="$(mktemp -d)"
    for bad in "gemini none claude" "claude bogus claude" "claude none claude;rm" "none none claude"; do
        read -r p r i <<< "$bad"
        _render_profile "$scratch" claude-main "Claude Code" "Manual review" "$p" "$r" "$i"
        assert_failure
        assert_output --partial "invalid agent id"
        cmp "$PROFILE_TEMPLATE" "$scratch/.tarnished/agent-profile.json"
    done
    rm -rf "$scratch"
}

# --- Maintenance read-back (Step 4) -------------------------------------------

# _populate <target_dir> <scaffold_options_json>: run
# populate_setup_state_from_manifest against <target_dir> and print the
# resulting globals as a selection-shaped JSON object.
_populate() {
    run bash -c '
        source "$1/setup.sh"
        UPGRADE_TARGET_DIR="$2"
        populate_setup_state_from_manifest "$(jq -n --argjson o "$3" "{scaffold_options:\$o}")" true
        jq -cn --arg p "$AI_PRIMARY_ID" --arg r "$AI_REVIEW_ID" --arg a "$AI_PROFILE" \
            --argjson c "$CODEX_ENABLED" --arg pd "$AI_PRIMARY_AGENT" --arg rd "$AI_REVIEW_AGENT" \
            --arg i "${AI_INSTALLED_AGENTS[*]}" \
            "{primary:\$p, review:\$r, ai_profile:\$a, codex_enabled:\$c,
              primary_display:\$pd, review_display:\$rd, installed:(\$i | split(\" \")),
              dual:(\$a == \"dual\")}"' _ "$SCRIPT_DIR" "$@"
}

# _manifest_options <selection_json>: the scaffold_options a scaffold of this
# row records (legacy keys plus identifier keys).
_manifest_options() {
    jq -c '{languages: [], services: [], ai_profile, codex_enabled,
        primary_agent_id: .primary, review_agent_id: .review, installed_agents: .installed}' <<< "$1"
}

# _write_profile <dir> <selection_json> [strip_ids]
_write_profile() {
    mkdir -p "$1/.tarnished"
    if [[ "${3:-}" == strip ]]; then
        jq '{ai_profile, primary_agent: .primary_display, review_agent: .review_display}' \
            <<< "$2" > "$1/.tarnished/agent-profile.json"
    else
        jq '{ai_profile, primary_agent: .primary_display, review_agent: .review_display,
            primary_agent_id: .primary, review_agent_id: .review,
            installed_agents: .installed}' <<< "$2" > "$1/.tarnished/agent-profile.json"
    fi
}

@test "read-back: every row round-trips from manifest identifier keys" {
    local scratch row
    scratch="$(mktemp -d)"
    for row in "$ROW1" "$ROW2" "$ROW3" "$ROW4" "$ROW5" "$ROW6"; do
        _populate "$scratch" "$(_manifest_options "$row")"
        assert_success
        _assert_json_equal "$row" "$output"
    done
    rm -rf "$scratch"
}

@test "read-back: every row round-trips from the profile when the manifest is legacy-shaped" {
    local scratch row legacy
    scratch="$(mktemp -d)"
    for row in "$ROW1" "$ROW2" "$ROW3" "$ROW4" "$ROW5" "$ROW6"; do
        _write_profile "$scratch" "$row"
        legacy="$(jq -c '{languages: [], services: [], ai_profile, codex_enabled}' <<< "$row")"
        _populate "$scratch" "$legacy"
        assert_success
        _assert_json_equal "$row" "$output"
    done
    rm -rf "$scratch"
}

@test "read-back: pre-#335 manifest and profile keep the legacy mapping" {
    local scratch
    scratch="$(mktemp -d)"
    _write_profile "$scratch" "$ROW2" strip
    _populate "$scratch" '{"ai_profile":"claude-main","codex_enabled":true}'
    _assert_json_equal "$ROW2" "$output"
    _populate "$scratch" '{"ai_profile":"claude-main","codex_enabled":false}'
    _assert_json_equal "$ROW1" "$output"
    _write_profile "$scratch" "$ROW6" strip
    _populate "$scratch" '{"ai_profile":"dual","codex_enabled":true}'
    _assert_json_equal "$ROW6" "$output"
    # manifest without agent keys at all: profile ai_profile, then .codex evidence
    _populate "$scratch" '{"languages":[]}'
    _assert_json_equal "$ROW6" "$output"
    rm -rf "$scratch"
}

@test "read-back: a profile with dual and row-2 ids warns and yields dual" {
    local scratch
    scratch="$(mktemp -d)"
    mkdir -p "$scratch/.tarnished"
    jq -n '{ai_profile:"dual", primary_agent:"Claude Code + Codex CLI",
        review_agent:"Cross-agent review", primary_agent_id:"claude",
        review_agent_id:"codex", installed_agents:["claude","codex"]}' \
        > "$scratch/.tarnished/agent-profile.json"
    run bash -c 'source "$1/setup.sh"; agent_selection_for_target "$2" "{\"ai_profile\":\"dual\",\"codex_enabled\":true}" 2>&1 >/dev/null' _ "$SCRIPT_DIR" "$scratch"
    assert_output --partial "agent profile identifier keys invalid or inconsistent with ai_profile; using legacy profile fields"
    _populate "$scratch" '{"ai_profile":"dual","codex_enabled":true}'
    assert_success
    _assert_json_equal "$ROW6" "$(tail -n 1 <<< "$output")"
    # codex-main with primary claude: the legacy field wins (row 4)
    jq '.ai_profile = "codex-main" | .review_agent_id = "none"' \
        "$scratch/.tarnished/agent-profile.json" > "$scratch/p" && mv "$scratch/p" "$scratch/.tarnished/agent-profile.json"
    _populate "$scratch" '{"ai_profile":"codex-main","codex_enabled":true}'
    _assert_json_equal "$ROW4" "$(tail -n 1 <<< "$output")"
    rm -rf "$scratch"
}

# --- CLI, prompt and console output (Step 5) ----------------------------------

# _in_scratch: run the rest of the test inside a fresh project directory.
_in_scratch() {
    SCRATCH="$(mktemp -d)"
    mkdir "$SCRATCH/proj"
    cd "$SCRATCH/proj"
}

teardown() {
    cd /
    case "${SCRATCH:-}" in
        /tmp/*) rm -rf "$SCRATCH" ;;
    esac
}

@test "FR-2: the four acceptance invocations scaffold and record the selection" {
    local spec args expected
    for spec in "--primary codex --reviewer claude|$ROW4" \
        "--primary claude --reviewer codex|$ROW2" \
        "--primary claude --reviewer none|$ROW1" \
        "--primary codex --reviewer none|$ROW5"; do
        _in_scratch
        args="${spec%%|*}"
        expected="${spec#*|}"
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" --lang rust $args -y proj
        assert_success
        run jq -c '{ai_profile, primary_agent_id, review_agent_id, installed_agents,
            primary_agent, review_agent}' .tarnished/agent-profile.json
        assert_output "$(jq -c '{ai_profile, primary_agent_id: .primary,
            review_agent_id: .review, installed_agents: .installed,
            primary_agent: .primary_display, review_agent: .review_display}' <<< "$expected")"
        run jq -c '.scaffold_options | {ai_profile, codex_enabled, primary_agent_id,
            review_agent_id, installed_agents}' .tarnished-manifest.json
        assert_output "$(jq -c '{ai_profile, codex_enabled, primary_agent_id: .primary,
            review_agent_id: .review, installed_agents: .installed}' <<< "$expected")"
        cd /
        rm -rf "$SCRATCH"
    done
}

@test "CLI rejects contradictions, unknown ids and missing values" {
    _in_scratch
    local spec
    for spec in \
        "--primary none|Unknown agent 'none' for --primary (valid: claude, codex, agy)" \
        "--reviewer gemini|Unknown agent 'gemini' for --reviewer (valid: claude, codex, agy, none)" \
        "--primary claude --reviewer claude|--primary and --reviewer name the same agent 'claude'" \
        "--ai-profile codex-main --primary claude|--ai-profile codex-main implies primary 'codex' and reviewer 'claude'" \
        "--ai-profile codex-main --reviewer none|--ai-profile codex-main implies primary 'codex'" \
        "--ai-profile dual --reviewer none|dual is a legacy profile and cannot be combined with --primary/--reviewer" \
        "--ai-profile solo|Unknown --ai-profile 'solo' (expected: claude-main, codex-main, dual)" \
        "--primary|--primary requires a value (one of: claude, codex, agy)" \
        "--reviewer|--reviewer requires a value (one of: claude, codex, agy, none)" \
        "--ai-profile dual --agy|dual is a legacy profile for Claude Code + Codex CLI and cannot install Antigravity CLI; use --primary/--reviewer instead" \
        "--gemini|Unknown option: --gemini"; do
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" --lang rust -y proj ${spec%%|*}
        assert_failure
        assert_output --partial "${spec#*|}"
    done
    [[ ! -e .tarnished ]]
}

@test "accepted combinations: --ai-profile claude-main --reviewer codex, --primary codex --codex" {
    _in_scratch
    run bash "$SETUP_SH" --lang rust --ai-profile claude-main --reviewer codex -y proj
    assert_success
    run jq -r .review_agent_id .tarnished/agent-profile.json
    assert_output "codex"
}

@test "maintenance modes reject the agent options" {
    _in_scratch
    local opt
    for opt in "--primary codex" "--reviewer none" "--codex" "--ai-profile dual"; do
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" --upgrade $opt -y
        assert_failure
        assert_output --partial "--upgrade does not accept agent selection (--primary, --reviewer, --ai-profile, agent install flags); the manifest records it"
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" --create-manifest $opt -y
        assert_failure
        assert_output --partial "--create-manifest does not accept agent selection"
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" --refresh $opt -y
        assert_failure
        assert_output --partial "--refresh accepts only --dry-run and --yes"
    done
}

@test "an existing project rejects the agent options as scaffold flags" {
    _in_scratch
    run bash "$SETUP_SH" --lang rust -y proj
    assert_success
    local opt
    for opt in "--primary codex" "--reviewer none" "--codex"; do
        # shellcheck disable=SC2086
        run bash "$SETUP_SH" $opt -y
        assert_failure
        assert_output --partial "Existing Tarnished project"
    done
}

@test "add-module warns about and resets the agent options" {
    _in_scratch
    run bash "$SETUP_SH" --monorepo --module backend:python -y monorepo
    assert_success
    cp .tarnished/agent-profile.json "$SCRATCH/profile-before"
    run bash "$SETUP_SH" --add-module frontend --lang node --codex --primary codex --reviewer none -y
    assert_success
    assert_output --partial "--codex is ignored in add-module mode (AI agents were set up by the original --monorepo init)"
    assert_output --partial "--primary is ignored in add-module mode"
    assert_output --partial "--reviewer is ignored in add-module mode"
    [[ ! -e .codex ]]
    cmp "$SCRATCH/profile-before" .tarnished/agent-profile.json
}

# _prompt <answers...> [-- <setup flags>]: drive prompt_agent_selection with
# scripted answers on a simulated TTY and print the resolved selection.
_prompt() {
    local -a answers=() flags=()
    while [[ $# -gt 0 && "$1" != -- ]]; do answers+=("$1"); shift; done
    [[ "${1:-}" != -- ]] || shift
    flags=("$@")
    run bash -c '
        source "$1/setup.sh"
        shift
        answers_file=$(mktemp)
        while [[ "$1" != ::: ]]; do printf "%s\n" "$1" >> "$answers_file"; shift; done
        shift
        check_tty_available() { return 0; }
        _agent_prompt_say() { :; }
        exec 4< "$answers_file"
        _agent_prompt_read() { local l; IFS= read -r l <&4; printf "%s" "$l"; }
        AI_INSTALL_REQUESTED=()
        for flag in "$@"; do AI_INSTALL_REQUESTED+=("${flag#--}"); done
        prompt_agent_selection > /dev/null
        resolve_cli_agent_selection' _ "$SCRIPT_DIR" "${answers[@]}" ::: "${flags[@]}"
}

@test "prompt: Enter/Enter yields claude/none, and claude/codex with --codex" {
    _prompt "" ""
    assert_success
    _assert_json_equal "$ROW1" "$output"
    _prompt "" "" -- --codex
    assert_success
    _assert_json_equal "$ROW2" "$output"
}

@test "prompt: explicit choices and invalid entries" {
    # primary 2 (codex), reviewer list is None, Claude Code -> default claude
    _prompt "2" ""
    _assert_json_equal "$ROW4" "$output"
    _prompt "2" "1"
    _assert_json_equal "$ROW5" "$output"
    _prompt "1" "2"
    _assert_json_equal "$ROW2" "$output"
    _prompt "1" "1" -- --codex
    _assert_json_equal "$ROW3" "$output"
    # invalid entries warn and use the defaults
    _prompt "9" "x"
    _assert_json_equal "$ROW1" "$output"
}

@test "prompt is skipped when a role option was given or no TTY is available" {
    run bash -c 'source "$1/setup.sh"; check_tty_available() { return 0; }
        _agent_prompt_read() { echo "SHOULD-NOT-READ"; exit 9; }
        AI_PROFILE_SET=true; AI_PROFILE=dual; prompt_agent_selection; echo skipped' _ "$SCRIPT_DIR"
    assert_output --partial "skipped"
    run bash -c 'source "$1/setup.sh"; check_tty_available() { return 0; }
        _agent_prompt_read() { exit 9; }
        AI_REVIEW_REQUESTED=none; prompt_agent_selection; echo skipped' _ "$SCRIPT_DIR"
    assert_output --partial "skipped"
    run bash -c 'source "$1/setup.sh"; check_tty_available() { return 1; }
        _agent_prompt_read() { exit 9; }
        prompt_agent_selection; resolve_cli_agent_selection' _ "$SCRIPT_DIR"
    _assert_json_equal "$ROW1" "$output"
}

@test "--help lists --primary, --reviewer and the generated agents" {
    run bash "$SETUP_SH" --help
    assert_success
    assert_output --partial "--primary <agent>"
    assert_output --partial "--reviewer <agent|none>"
    assert_output --partial "Available Agents:"
    assert_output --partial "claude              Claude Code (always installed)"
    assert_output --partial "--codex             Install Codex CLI (optional agent"
}

@test "summary and banner report installed agents and the .agents skills line" {
    _in_scratch
    run bash "$SETUP_SH" --lang rust -y proj
    assert_output --partial "Installed agents:     Claude Code"
    refute_output --partial ".agents skills"
    refute_output --partial "Codex workflow:"
    cd /
    rm -rf "$SCRATCH"
    _in_scratch
    run bash "$SETUP_SH" --lang rust --codex -y proj
    assert_output --partial "Installed agents:     Claude Code, Codex CLI"
    assert_output --partial ".agents skills (Codex CLI): issue → design → implement → review → pr"
}

# --- Cross-version and equivalence (Step 9) -----------------------------------

# _scaffold_in <dir> <args...>: scaffold project "proj" into <dir>.
_scaffold_in() {
    local dir="$1"
    shift
    mkdir -p "$dir"
    (cd "$dir" && bash "$SETUP_SH" --lang rust "$@" -y proj >/dev/null 2>&1)
}

@test "FR-3: legacy invocations and their new-option equivalents produce identical trees" {
    _in_scratch
    local pair legacy new
    for pair in "|--primary claude --reviewer none" \
        "--ai-profile claude-main|--primary claude" \
        "--codex|--primary claude --reviewer codex" \
        "--ai-profile claude-main --codex|--codex" \
        "--codex|--reviewer codex" \
        "--ai-profile codex-main|--primary codex" \
        "--ai-profile codex-main|--primary codex --reviewer claude" \
        "--ai-profile codex-main|--ai-profile codex-main --codex" \
        "--ai-profile dual|--ai-profile dual --codex"; do
        legacy="${pair%%|*}"
        new="${pair#*|}"
        rm -rf "$SCRATCH/a" "$SCRATCH/b"
        # shellcheck disable=SC2086
        _scaffold_in "$SCRATCH/a" $legacy
        # shellcheck disable=SC2086
        _scaffold_in "$SCRATCH/b" $new
        # The manifest timestamp is the only expected difference.
        for side in a b; do
            jq 'del(.created_at)' "$SCRATCH/$side/.tarnished-manifest.json" > "$SCRATCH/m"
            mv "$SCRATCH/m" "$SCRATCH/$side/.tarnished-manifest.json"
        done
        run diff -r "$SCRATCH/a" "$SCRATCH/b"
        if [[ "$status" -ne 0 ]]; then
            echo "legacy '$legacy' vs new '$new' differ:" >&2
            echo "$output" >&2
            return 1
        fi
    done
}

# Pre-#335 values recorded from scaffolds of c0dd635 (design #335 D6 item 2).
GOLDEN_ROLES='{"orchestrator":{"agent":"primary","model":null},"designer":{"agent":"primary","model":null},"executor":{"agent":"primary","model":null},"external-reviewer":{"agent":"review"}}'
GOLDEN_POST_PLAIN='# mise Runtime Setup|# Claude Code Setup|# Rust Development Tools Setup|# Claude Code Plugin Setup|'
GOLDEN_POST_CODEX='# mise Runtime Setup|# Claude Code Setup|# Rust Development Tools Setup|# Codex CLI Setup|# Claude Code Plugin Setup|'
GOLDEN_GI_PLAIN='# Claude Code (track project configs only)|# Serena MCP working files|# Local screenshots (manual UI testing)|'
GOLDEN_GI_CODEX='# Codex CLI (track shared config only)|# Codex Agent Skills (track shared workflow skills)|# Claude Code (track project configs only)|# Serena MCP working files|# Local screenshots (manual UI testing)|'

@test "FR-3: golden selection values per legacy invocation" {
    _in_scratch
    local spec args expected codex dir f n=0
    for spec in "|$ROW1" "--ai-profile claude-main|$ROW1" "--codex|$ROW2" \
        "--ai-profile claude-main --codex|$ROW2" "--ai-profile codex-main|$ROW4" \
        "--ai-profile dual|$ROW6" "--ai-profile dual --codex|$ROW6"; do
        args="${spec%%|*}"
        expected="${spec#*|}"
        codex="$(jq -r .codex_enabled <<< "$expected")"
        n=$((n + 1))
        dir="$SCRATCH/g$n"
        # shellcheck disable=SC2086
        _scaffold_in "$dir" $args
        # profile: the four legacy keys and roles, exactly, once the new keys are deleted
        run jq -cS 'del(.primary_agent_id, .review_agent_id, .installed_agents)' "$dir/.tarnished/agent-profile.json"
        assert_output "$(jq -cS --argjson roles "$GOLDEN_ROLES" '{ai_profile, primary_agent: .primary_display,
            review_agent: .review_display, workflow_source: ".tarnished/workflows", roles: $roles}' <<< "$expected")"
        # CLAUDE.md / AGENTS.md profile lines
        run sed -n '13,15p' "$dir/CLAUDE.md"
        assert_output "$(jq -r '"- **AI Profile**: `\(.ai_profile)`\n- **Primary Agent**: \(.primary_display)\n- **Review Agent**: \(.review_display)"' <<< "$expected")"
        if [[ "$codex" == true ]]; then
            run grep -E '^- \*\*(Profile|Primary agent|Review agent)\*\*' "$dir/AGENTS.md"
            assert_output "$(jq -r '"- **Profile**: `\(.ai_profile)`\n- **Primary agent**: `\(.primary_display)`\n- **Review agent**: `\(.review_display)`"' <<< "$expected")"
        fi
        # presence/absence of the agent assets follows codex_enabled
        for f in AGENTS.md .agents/skills/flow/SKILL.md .codex/config.toml .devcontainer/scripts/setup_codex.sh; do
            run test -e "$dir/$f"
            if [[ "$codex" == true ]]; then assert_success; else assert_failure; fi
        done
        # post.sh and .gitignore marker order
        run bash -c 'grep "^# .* Setup$" "$1" | tr "\n" "|"' _ "$dir/.devcontainer/scripts/post.sh"
        if [[ "$codex" == true ]]; then assert_output "$GOLDEN_POST_CODEX"; else assert_output "$GOLDEN_POST_PLAIN"; fi
        run bash -c 'grep "^# " "$1" | tr "\n" "|"' _ "$dir/.gitignore"
        if [[ "$codex" == true ]]; then assert_output "$GOLDEN_GI_CODEX"; else assert_output "$GOLDEN_GI_PLAIN"; fi
        # manifest legacy keys
        run jq -c '.scaffold_options | {ai_profile, codex_enabled}' "$dir/.tarnished-manifest.json"
        assert_output "$(jq -c '{ai_profile, codex_enabled}' <<< "$expected")"
    done
}

@test "round-trip: every row survives scaffold, read-back, --create-manifest and --upgrade" {
    _in_scratch
    local spec args row n=0 dir selection options before
    for spec in "--primary claude --reviewer none|$ROW1" "--codex|$ROW2" \
        "--codex --reviewer none|$ROW3" "--ai-profile codex-main|$ROW4" \
        "--primary codex --reviewer none|$ROW5" "--ai-profile dual|$ROW6"; do
        args="${spec%%|*}"
        row="${spec#*|}"
        n=$((n + 1))
        dir="$SCRATCH/r$n"
        # 1. the resolver result S for this invocation equals the row
        # shellcheck disable=SC2086
        _lib agent_selection_resolve $(sed 's/--codex/--install codex/' <<< "$args")
        assert_success
        selection="$output"
        _assert_json_equal "$row" "$selection"
        # shellcheck disable=SC2086
        _scaffold_in "$dir" $args
        options="$(jq -c .scaffold_options "$dir/.tarnished-manifest.json")"
        # 2. from_options on the manifest and on the profile each equal S
        _lib agent_selection_from_options "$options"
        assert_success
        _assert_json_equal "$selection" "$output"
        _lib agent_selection_from_options "$(cat "$dir/.tarnished/agent-profile.json")"
        assert_success
        _assert_json_equal "$selection" "$output"
        # 3. globals after populate_setup_state_from_manifest equal S
        _populate "$dir" "$options"
        assert_success
        _assert_json_equal "$selection" "$output"
        # 4. --create-manifest after deleting the manifest reproduces scaffold_options
        git -C "$dir" init -q
        git -C "$dir" add -A
        git -C "$dir" -c user.email=t@e -c user.name=t commit -q -m scaffold
        rm "$dir/.tarnished-manifest.json"
        run bash -c 'cd "$1" && bash "$2" --create-manifest -y' _ "$dir" "$SETUP_SH"
        assert_success
        run jq -c .scaffold_options "$dir/.tarnished-manifest.json"
        assert_output "$options"
        # 5. --upgrade keeps ai_profile and the identifier keys
        git -C "$dir" add -A
        git -C "$dir" -c user.email=t@e -c user.name=t commit -q -m manifest
        before="$(jq -cS '{ai_profile, primary_agent_id, review_agent_id, installed_agents}' <<< "$options")"
        run bash -c 'cd "$1" && bash "$2" --upgrade -y' _ "$dir" "$SETUP_SH"
        assert_success
        assert_output --partial "Manifest updated"
        run jq -cS '.scaffold_options | {ai_profile, primary_agent_id, review_agent_id, installed_agents}' \
            "$dir/.tarnished-manifest.json"
        assert_output "$before"
        run jq -cS '{ai_profile, primary_agent_id, review_agent_id, installed_agents}' \
            "$dir/.tarnished/agent-profile.json"
        assert_output "$before"
    done
}

# --- #336: Antigravity CLI (agy) ----------------------------------------------

# Expected selection JSON per agy row of design #336 §Data Flow 1.
AGY_REVIEW='{"primary":"claude","review":"agy","installed":["claude","agy"],"ai_profile":"claude-main","codex_enabled":false,"primary_display":"Claude Code","review_display":"Antigravity CLI","dual":false}'
AGY_PRIMARY='{"primary":"agy","review":"claude","installed":["claude","agy"],"ai_profile":"claude-main","codex_enabled":false,"primary_display":"Antigravity CLI","review_display":"Claude Code","dual":false}'
AGY_CODEX_REVIEW='{"primary":"agy","review":"codex","installed":["claude","codex","agy"],"ai_profile":"claude-main","codex_enabled":true,"primary_display":"Antigravity CLI","review_display":"Codex CLI","dual":false}'
CODEX_AGY_REVIEW='{"primary":"codex","review":"agy","installed":["claude","codex","agy"],"ai_profile":"codex-main","codex_enabled":true,"primary_display":"Codex CLI","review_display":"Antigravity CLI","dual":false}'
CODEX_AND_AGY='{"primary":"claude","review":"codex","installed":["claude","codex","agy"],"ai_profile":"claude-main","codex_enabled":true,"primary_display":"Claude Code","review_display":"Codex CLI","dual":false}'
AGY_NO_REVIEW='{"primary":"agy","review":"none","installed":["claude","agy"],"ai_profile":"claude-main","codex_enabled":false,"primary_display":"Antigravity CLI","review_display":"Manual review","dual":false}'

@test "#336 agy rows resolve as in the selection table" {
    _resolves_to "$AGY_REVIEW" --install agy
    _resolves_to "$AGY_REVIEW" --primary claude --reviewer agy
    _resolves_to "$AGY_PRIMARY" --primary agy
    _resolves_to "$AGY_PRIMARY" --primary agy --reviewer claude
    _resolves_to "$AGY_CODEX_REVIEW" --primary agy --reviewer codex
    _resolves_to "$CODEX_AGY_REVIEW" --primary codex --reviewer agy
    _resolves_to "$CODEX_AND_AGY" --install codex --install agy
    _resolves_to "$CODEX_AND_AGY" --install agy --install codex
    _resolves_to "$AGY_NO_REVIEW" --primary agy --reviewer none
}

@test "#336 dual cannot install agy; dual with codex still resolves" {
    _lib agent_selection_resolve --ai-profile dual --install agy
    assert_failure
    assert_output --partial "dual is a legacy profile for Claude Code + Codex CLI and cannot install Antigravity CLI; use --primary/--reviewer instead"
    _lib agent_selection_resolve --ai-profile dual --install codex --install agy
    assert_failure
    _resolves_to "$ROW6" --ai-profile dual --install codex
}

@test "#336 FR-1: the four acceptance invocations scaffold and record the selection" {
    local spec args expected
    for spec in "--primary agy --reviewer claude|$AGY_PRIMARY" \
        "--primary claude --reviewer agy|$AGY_REVIEW" \
        "--primary agy --reviewer codex|$AGY_CODEX_REVIEW" \
        "--primary codex --reviewer agy|$CODEX_AGY_REVIEW"; do
        _in_scratch
        args="${spec%%|*}"
        expected="${spec#*|}"
        # shellcheck disable=SC2086
        HOME="$SCRATCH" run bash "$SETUP_SH" --lang rust $args -y proj
        assert_success
        run jq -c '{ai_profile, primary_agent_id, review_agent_id, installed_agents,
            primary_agent, review_agent}' .tarnished/agent-profile.json
        assert_output "$(jq -c '{ai_profile, primary_agent_id: .primary,
            review_agent_id: .review, installed_agents: .installed,
            primary_agent: .primary_display, review_agent: .review_display}' <<< "$expected")"
        run jq -c '.scaffold_options | {ai_profile, codex_enabled, primary_agent_id,
            review_agent_id, installed_agents}' .tarnished-manifest.json
        assert_output "$(jq -c '{ai_profile, codex_enabled, primary_agent_id: .primary,
            review_agent_id: .review, installed_agents: .installed}' <<< "$expected")"
        # Every combination installs the agy assets; Codex ones also Codex's.
        [[ -f .agents/mcp_config.json && -f .devcontainer/scripts/setup_agy.sh ]]
        grep -qxF "# Antigravity CLI Setup" .devcontainer/scripts/post.sh
        if jq -e '.codex_enabled' <<< "$expected" > /dev/null; then
            [[ -f .codex/config.toml ]]
            grep -qxF "# Codex CLI Setup" .devcontainer/scripts/post.sh
        else
            [[ ! -e .codex ]]
        fi
        [[ ! -e "$SCRATCH/.gemini" ]]
        cd /
        rm -rf "$SCRATCH"
    done
}

@test "#336 CLI: --ai-profile dual --agy fails before any file is written" {
    _in_scratch
    run bash "$SETUP_SH" --lang rust --ai-profile dual --agy -y proj
    assert_failure
    assert_output --partial "cannot install Antigravity CLI"
    [[ -z "$(ls -A)" ]]
}

@test "#336 agy rows round-trip through from_options, the manifest and the profile" {
    local scratch row legacy
    scratch="$(mktemp -d)"
    for row in "$AGY_REVIEW" "$AGY_PRIMARY" "$AGY_CODEX_REVIEW" "$CODEX_AGY_REVIEW" \
        "$CODEX_AND_AGY" "$AGY_NO_REVIEW"; do
        _lib agent_selection_from_options "$(_options_json "$row")"
        assert_success
        _assert_json_equal "$row" "$output"
        _populate "$scratch" "$(_manifest_options "$row")"
        assert_success
        _assert_json_equal "$row" "$output"
        _write_profile "$scratch" "$row"
        legacy="$(jq -c '{languages: [], services: [], ai_profile, codex_enabled}' <<< "$row")"
        _populate "$scratch" "$legacy"
        assert_success
        _assert_json_equal "$row" "$output"
    done
    rm -rf "$scratch"
}

@test "#336 prompt offers agy for both roles" {
    # primary 3 (agy); reviewer list is None, Claude Code, Codex CLI -> default claude
    _prompt "3" ""
    assert_success
    _assert_json_equal "$AGY_PRIMARY" "$output"
    _prompt "3" "3"
    _assert_json_equal "$AGY_CODEX_REVIEW" "$output"
    # primary 1 (claude); reviewer 3 = agy
    _prompt "1" "3"
    _assert_json_equal "$AGY_REVIEW" "$output"
    _prompt "" "" -- --agy
    _assert_json_equal "$AGY_REVIEW" "$output"
}

@test "#336 --help lists agy and --agy" {
    run bash "$SETUP_SH" --help
    assert_success
    assert_output --partial "agy                 Antigravity CLI"
    assert_output --partial "--agy               Install Antigravity CLI (optional agent; no role by itself)"
}
