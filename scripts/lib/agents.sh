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
    "agy|Antigravity CLI|agy|optional|true|.agents/mcp_config.json,.tarnished/review-agy.json"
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

# Print the display names of the given ids, comma-separated.
# Usage: agent_display_list <id>...    e.g. "Claude Code, Codex CLI"
agent_display_list() {
    local -a names=()
    local id
    for id in "$@"; do
        names+=("$(agent_field "$id" display)")
    done
    local joined
    joined="$(printf '%s, ' "${names[@]}")"
    printf '%s\n' "${joined%, }"
}

# Print the post.sh install-block marker of an agent: "# <display> Setup"
# (for example "# Codex CLI Setup", "# Antigravity CLI Setup").
# Usage: agent_postsh_marker <id>
# Returns 1 for an unknown id.
agent_postsh_marker() {
    local display
    display="$(agent_field "${1:-}" display)" || return 1
    printf '# %s Setup\n' "$display"
}

# Print the post.sh markers of every optional agent, one per line, in
# definition order. Blocks that must stay above the agent CLI blocks use
# these as post_sh_add_block "before" markers.
# Usage: agent_optional_postsh_markers
agent_optional_postsh_markers() {
    local id
    while IFS= read -r id; do
        agent_postsh_marker "$id"
    done < <(agent_optional_ids)
}

# Print the legacy ai_profile values as a comma-separated list.
# Usage: agent_legacy_profiles_text
agent_legacy_profiles_text() {
    local IFS=','
    local joined="${AI_PROFILE_LEGACY_VALUES[*]}"
    printf '%s\n' "${joined//,/, }"
}

# =============================================================================
# Selection
# =============================================================================

# Default reviewer: the first agent in definition order that is installed
# and is not the primary, else "none".
# Usage: _agent_default_reviewer <primary> <installed_id>...
_agent_default_reviewer() {
    local primary="$1" id
    shift
    while IFS= read -r id; do
        [[ "$id" != "$primary" ]] || continue
        if [[ " $* " == *" $id "* ]]; then
            printf '%s\n' "$id"
            return 0
        fi
    done < <(agent_ids)
    printf '%s\n' "$AGENT_REVIEW_NONE"
}

# Emit the selection JSON from resolved values. Installed ids are emitted in
# definition order regardless of the order given.
# Usage: _agent_selection_json <primary> <review> <dual_bool> <installed_id>...
_agent_selection_json() {
    local primary="$1" review="$2" dual="$3" id
    shift 3
    local -a ordered=()
    while IFS= read -r id; do
        if [[ " $* " == *" $id "* ]]; then
            ordered+=("$id")
        fi
    done < <(agent_ids)

    local ai_profile primary_display review_display
    if [[ "$dual" == true ]]; then
        ai_profile="dual"
        primary_display="$AGENT_DUAL_PRIMARY_DISPLAY"
        review_display="$AGENT_DUAL_REVIEW_DISPLAY"
    else
        # Legacy projection (frozen): only a Codex primary maps to codex-main.
        if [[ "$primary" == "codex" ]]; then
            ai_profile="codex-main"
        else
            ai_profile="claude-main"
        fi
        primary_display="$(agent_field "$primary" display)"
        if [[ "$review" == "$AGENT_REVIEW_NONE" ]]; then
            review_display="$AGENT_NO_REVIEW_DISPLAY"
        else
            review_display="$(agent_field "$review" display)"
        fi
    fi

    printf '%s\n' "${ordered[@]}" | jq -Rsc \
        --arg primary "$primary" \
        --arg review "$review" \
        --arg ai_profile "$ai_profile" \
        --arg primary_display "$primary_display" \
        --arg review_display "$review_display" \
        --argjson dual "$dual" '
        (split("\n") | map(select(length > 0))) as $installed |
        {
            primary: $primary,
            review: $review,
            installed: $installed,
            ai_profile: $ai_profile,
            codex_enabled: ($installed | index("codex") != null),
            primary_display: $primary_display,
            review_display: $review_display,
            dual: $dual
        }'
}

# Resolve CLI / prompt inputs into a selection. This is the only place where
# the selection rules live (design #335 §Data Flow 1). Pure: no globals are
# read or written. Prints the selection JSON and returns 0, or prints an
# error with print_error and returns 1.
#
# Usage: agent_selection_resolve [--primary <id>] [--reviewer <id|none>]
#                                [--ai-profile <profile>] [--install <id>]...
agent_selection_resolve() {
    local primary="" reviewer="" profile="" profile_set=false
    local -a installs=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --primary) primary="${2:-}"; shift 2 || shift ;;
            --reviewer) reviewer="${2:-}"; shift 2 || shift ;;
            --ai-profile) profile="${2:-}"; profile_set=true; shift 2 || shift ;;
            --install) installs+=("${2:-}"); shift 2 || shift ;;
            *)
                print_error "agent_selection_resolve: unknown argument '$1'"
                return 1
                ;;
        esac
    done

    if [[ -n "$primary" ]] && ! agent_is_known "$primary"; then
        print_error "Unknown agent '${primary}' for --primary (valid: $(agent_ids_text))"
        return 1
    fi
    if [[ -n "$reviewer" ]] && [[ "$reviewer" != "$AGENT_REVIEW_NONE" ]] &&
        ! agent_is_known "$reviewer"; then
        print_error "Unknown agent '${reviewer}' for --reviewer (valid: $(agent_ids_text "$AGENT_REVIEW_NONE"))"
        return 1
    fi
    local id
    for id in "${installs[@]}"; do
        if ! agent_is_known "$id"; then
            print_error "Unknown agent '${id}' (valid: $(agent_ids_text))"
            return 1
        fi
    done
    if [[ "$profile_set" == true ]]; then
        local legacy known_profile=false
        for legacy in "${AI_PROFILE_LEGACY_VALUES[@]}"; do
            [[ "$legacy" == "$profile" ]] && known_profile=true
        done
        if [[ "$known_profile" != true ]]; then
            print_error "Unknown --ai-profile '${profile}' (expected: $(agent_legacy_profiles_text))"
            return 1
        fi
    fi

    # Implied installation: always agents + install flags + named agents.
    local -a installed=()
    while IFS= read -r id; do
        installed+=("$id")
    done < <(agent_always_ids)
    installed+=("${installs[@]}")
    [[ -z "$primary" ]] || installed+=("$primary")
    if [[ -n "$reviewer" ]] && [[ "$reviewer" != "$AGENT_REVIEW_NONE" ]]; then
        installed+=("$reviewer")
    fi

    local sel_primary sel_review
    case "$profile" in
        dual)
            if [[ -n "$primary" || -n "$reviewer" ]]; then
                print_error "dual is a legacy profile and cannot be combined with --primary/--reviewer"
                return 1
            fi
            # dual's agent set is frozen to the always agents + Codex: under
            # dual every installed agent is primary, so installing another
            # agent would extend dual to it (design #336 §Data Flow 1).
            for id in "${installs[@]}"; do
                if [[ "$id" != "codex" ]] &&
                    [[ "$(agent_field "$id" install)" != "always" ]]; then
                    print_error "dual is a legacy profile for ${AGENT_DUAL_PRIMARY_DISPLAY} and cannot install $(agent_field "$id" display); use --primary/--reviewer instead"
                    return 1
                fi
            done
            installed+=("codex")
            _agent_selection_json "claude" "$AGENT_REVIEW_NONE" true "${installed[@]}"
            return 0
            ;;
        claude-main | codex-main)
            local implied_primary="claude"
            if [[ "$profile" == "codex-main" ]]; then
                implied_primary="codex"
                installed+=("codex")
            fi
            local implied_review
            implied_review="$(_agent_default_reviewer "$implied_primary" "${installed[@]}")"
            if { [[ -n "$primary" ]] && [[ "$primary" != "$implied_primary" ]]; } ||
                { [[ -n "$reviewer" ]] && [[ "$reviewer" != "$implied_review" ]]; }; then
                print_error "--ai-profile ${profile} implies primary '${implied_primary}' and reviewer '${implied_review}'; remove --primary/--reviewer or make them agree"
                return 1
            fi
            sel_primary="$implied_primary"
            sel_review="$implied_review"
            ;;
        *)
            sel_primary="${primary:-$(agent_ids | head -n 1)}"
            if [[ -n "$reviewer" ]]; then
                sel_review="$reviewer"
            else
                sel_review="$(_agent_default_reviewer "$sel_primary" "${installed[@]}")"
            fi
            ;;
    esac

    if [[ "$sel_review" != "$AGENT_REVIEW_NONE" ]] && [[ "$sel_review" == "$sel_primary" ]]; then
        print_error "--primary and --reviewer name the same agent '${sel_primary}'; choose a different reviewer or --reviewer none"
        return 1
    fi

    _agent_selection_json "$sel_primary" "$sel_review" false "${installed[@]}"
}

# Frozen pre-#335 mapping from the legacy keys to a selection. An unknown
# ai_profile maps like claude-main, as derive_agent_names did.
# Usage: agent_selection_from_legacy <ai_profile> <codex_enabled>
agent_selection_from_legacy() {
    local ai_profile="${1:-claude-main}" codex_enabled="${2:-false}"
    case "$ai_profile" in
        codex-main)
            agent_selection_resolve --primary codex --reviewer claude
            ;;
        dual)
            agent_selection_resolve --ai-profile dual
            ;;
        *)
            if [[ "$codex_enabled" == true ]]; then
                agent_selection_resolve --primary claude --reviewer codex
            else
                agent_selection_resolve --primary claude --reviewer "$AGENT_REVIEW_NONE"
            fi
            ;;
    esac
}

# Classify the identifier keys of a profile / scaffold_options object:
#   absent   no identifier key, or any of them still an unrendered {{...}}
#   present  all three keys present and rendered (validity not yet checked)
#   invalid  not an object, or only some of the three keys present
# Usage: agent_options_id_shape <json_object>
agent_options_id_shape() {
    local shape
    shape=$(printf '%s' "${1:-}" | jq -r '
        if type != "object" then "invalid"
        else
            [has("primary_agent_id"), has("review_agent_id"), has("installed_agents")] as $has |
            def unrendered: type == "string" and contains("{{");
            if ($has | any | not) then "absent"
            elif ([.primary_agent_id, .review_agent_id, (.installed_agents | arrays | .[]),
                   (.installed_agents | strings)] | any(unrendered)) then "absent"
            elif ($has | all) then "present"
            else "invalid" end
        end' 2>/dev/null) || shape="invalid"
    printf '%s\n' "${shape:-invalid}"
}

# Read a selection from a profile object or a manifest scaffold_options
# object.
#
# It reads the identifier keys together with ai_profile from the same
# object. When the identifier keys are present, rendered, valid and
# consistent with ai_profile, they give primary, review and installed, and
# ai_profile == "dual" additionally restores the dual selection. When they
# are absent or unrendered, the legacy keys are used. When they are present
# but invalid or inconsistent, it returns 1.
#
# "Present" means all three keys (a subset is invalid). <codex_evidence> is
# the codex_enabled fallback for objects that carry no codex_enabled key
# (a profile); it is only used on the legacy path.
#
# Usage: agent_selection_from_options <json_object> [<codex_evidence_bool>]
agent_selection_from_options() {
    local json="${1:-}" codex_evidence="${2:-false}"
    local shape
    shape="$(agent_options_id_shape "$json")"

    case "$shape" in
        absent)
            local legacy_profile legacy_codex
            legacy_profile=$(printf '%s' "$json" | jq -r '.ai_profile // "claude-main" | strings')
            legacy_codex=$(printf '%s' "$json" | jq -r '
                if (.codex_enabled | type) == "boolean" then .codex_enabled else "" end')
            [[ -n "$legacy_codex" ]] || legacy_codex="$codex_evidence"
            agent_selection_from_legacy "${legacy_profile:-claude-main}" "$legacy_codex"
            return
            ;;
        present) ;;
        *) return 1 ;;
    esac

    local always_json
    always_json=$(agent_always_ids | jq -R . | jq -sc .)

    # Validity and ai_profile consistency (design #335 §Data Flow 3). The
    # consistency facts are frozen legacy-projection knowledge.
    local fields
    fields=$(printf '%s' "$json" | jq -r \
        --argjson ids "$(agent_ids_json)" \
        --argjson always "$always_json" \
        --arg none "$AGENT_REVIEW_NONE" '
        (.primary_agent_id | type == "string" and IN($ids[])) and
        (.review_agent_id | type == "string" and (IN($ids[]) or . == $none)) and
        (.installed_agents | type == "array" and all(.[]; type == "string" and IN($ids[]))
            and (unique | length) == length) and
        (.primary_agent_id as $p | .installed_agents | index($p) != null) and
        (.review_agent_id == $none or
            (.review_agent_id != .primary_agent_id and
             (.review_agent_id as $r | .installed_agents | index($r) != null))) and
        (.installed_agents as $inst | all($always[]; . as $a | $inst | index($a) != null)) and
        ((has("ai_profile") | not) or
            (.ai_profile == "dual" and .primary_agent_id == "claude" and
                .review_agent_id == $none and (.installed_agents | index("codex") != null)) or
            (.ai_profile == "codex-main" and .primary_agent_id == "codex") or
            (.ai_profile == "claude-main" and .primary_agent_id != "codex"))
        | if . then "ok" else "bad" end' 2>/dev/null) || return 1
    [[ "$fields" == "ok" ]] || return 1

    local primary review dual
    primary=$(printf '%s' "$json" | jq -r '.primary_agent_id')
    review=$(printf '%s' "$json" | jq -r '.review_agent_id')
    dual=$(printf '%s' "$json" | jq -r '.ai_profile == "dual"')
    local -a installed=()
    local id
    while IFS= read -r id; do
        installed+=("$id")
    done < <(printf '%s' "$json" | jq -r '.installed_agents[]')

    _agent_selection_json "$primary" "$review" "$dual" "${installed[@]}"
}
