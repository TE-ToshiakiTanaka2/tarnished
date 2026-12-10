#!/bin/bash
# Constants below are consumed by the files that source this library.
# shellcheck disable=SC2034
# =============================================================================
# Agent Definition Library (#335)
# =============================================================================
# The single definition of the AI coding agents Tarnished knows about, plus
# the selection resolver that turns CLI / prompt / persisted inputs into a
# primary agent, an external reviewer and an installed set.
#
# Sourced by scripts/lib/common.sh after the print_* helpers. Every
# installer-side consumer (setup.sh validation, help, prompts, plugin
# loading, manifest validation, placeholder rendering) derives its agent
# list from AGENT_DEFINITIONS instead of repeating it.
#
# The block between the "agent definition" markers is copied byte-for-byte
# into templates/core/.devcontainer/scripts/refresh-assets.sh, which runs
# standalone in generated projects and cannot source this file.
# tests/agent_definition.bats fails when the two copies diverge.
#
# Usage:
#   source "${SCRIPT_DIR}/scripts/lib/agents.sh"   # normally via common.sh
# =============================================================================

# Guard against multiple sourcing (the constants below are readonly)
[[ -n "${_AGENTS_SH_LOADED:-}" ]] && return
_AGENTS_SH_LOADED=1

# Record fields: id|display|command|install|reads_shared|destinations
#   id           CLI command name, ^[a-z][a-z0-9-]*$, never "none"
#   install      always (fixed plugin slot) | optional (templates/<id>/plugin.sh)
#   reads_shared reads the shared AGENTS.md + .agents/skills assets
#   destinations comma-separated refresh destinations owned by the agent
# >>> agent definition >>>
readonly -a AGENT_DEFINITIONS=(
    "claude|Claude Code|claude|always|false|"
    "codex|Codex CLI|codex|optional|true|.codex/config.toml"
)
readonly -a SHARED_AGENT_DESTINATIONS=(".agents/skills")
readonly -a AI_PROFILE_LEGACY_VALUES=("claude-main" "codex-main" "dual")
# <<< agent definition <<<
readonly SHARED_AGENT_ASSETS_SOURCE="codex"   # flavor dir holding AGENTS.md + .agents/skills
readonly AGENT_REVIEW_NONE="none"

# Display strings of the legacy dual profile and of "no configured reviewer".
# These are frozen pre-#335 projections, not an agent enumeration.
readonly AGENT_DUAL_PRIMARY_DISPLAY="Claude Code + Codex CLI"
readonly AGENT_DUAL_REVIEW_DISPLAY="Cross-agent review"
readonly AGENT_NO_REVIEW_DISPLAY="Manual review"

# =============================================================================
# Accessors
# =============================================================================

# Print every agent id, one per line, in definition order.
# Usage: agent_ids
agent_ids() {
    local record
    for record in "${AGENT_DEFINITIONS[@]}"; do
        printf '%s\n' "${record%%|*}"
    done
}

# Print the ids whose installation class is "optional" (these get a --<id>
# install flag and a templates/<id>/plugin.sh load), in definition order.
# Usage: agent_optional_ids
agent_optional_ids() {
    local id
    while IFS= read -r id; do
        if [[ "$(agent_field "$id" install)" == "optional" ]]; then
            printf '%s\n' "$id"
        fi
    done < <(agent_ids)
}

# Print the ids whose installation class is "always" (installed in every
# root scaffold), in definition order.
# Usage: agent_always_ids
agent_always_ids() {
    local id
    while IFS= read -r id; do
        if [[ "$(agent_field "$id" install)" == "always" ]]; then
            printf '%s\n' "$id"
        fi
    done < <(agent_ids)
}

# Membership test. "none" is never a known agent.
# Usage: agent_is_known <id>
agent_is_known() {
    local candidate="${1:-}" record
    [[ -n "$candidate" ]] || return 1
    for record in "${AGENT_DEFINITIONS[@]}"; do
        if [[ "${record%%|*}" == "$candidate" ]]; then
            return 0
        fi
    done
    return 1
}

# Print one field of an agent record.
# Usage: agent_field <id> <display|command|install|reads_shared|destinations>
# Returns 1 for an unknown id or field.
agent_field() {
    local wanted_id="${1:-}" field="${2:-}" record
    local id display command install reads_shared destinations
    for record in "${AGENT_DEFINITIONS[@]}"; do
        IFS='|' read -r id display command install reads_shared destinations <<< "$record"
        [[ "$id" == "$wanted_id" ]] || continue
        case "$field" in
            display) printf '%s\n' "$display" ;;
            command) printf '%s\n' "$command" ;;
            install) printf '%s\n' "$install" ;;
            reads_shared) printf '%s\n' "$reads_shared" ;;
            destinations) printf '%s\n' "$destinations" ;;
            *) return 1 ;;
        esac
        return 0
    done
    return 1
}

# Print every id as a compact JSON array, e.g. ["claude","codex"].
# Usage: agent_ids_json
agent_ids_json() {
    agent_ids | jq -R . | jq -sc .
}

# Print the ids as a comma-separated list, followed by any extra tokens.
# Usage: agent_ids_text [<extra>...]    e.g. agent_ids_text none
agent_ids_text() {
    local -a items=()
    local id
    while IFS= read -r id; do
        items+=("$id")
    done < <(agent_ids)
    items+=("$@")
    local IFS=','
    local joined="${items[*]}"
    printf '%s\n' "${joined//,/, }"
}

# Print the legacy ai_profile values as a comma-separated list.
# Usage: agent_legacy_profiles_text
agent_legacy_profiles_text() {
    local IFS=','
    local joined="${AI_PROFILE_LEGACY_VALUES[*]}"
    printf '%s\n' "${joined//,/, }"
}

