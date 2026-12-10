#!/bin/bash
# =============================================================================
# Antigravity CLI (agy) external reviewer runner (#336)
# =============================================================================
# Runs `agy` headlessly as the /review external reviewer, read-only, and
# reports a review only when the run is proven successful and the reviewed
# worktree is unchanged. Anything else is a failed run that never yields a
# review.
#
# Usage:
#   bash .claude/scripts/review-agy.sh --probe
#   bash .claude/scripts/review-agy.sh --worktree <dir> --prompt-file <file> \
#        [--meta-file <file>] [--timeout <seconds>]
#
# Exit codes:
#   0  probe: available (stdout: auth=account|api-key); run: review succeeded
#      (stdout: the review response)
#   2  usage error
#   3  unavailable: not installed, not signed in and no GEMINI_API_KEY, or
#      jq / git / timeout missing
#   4  run failed: timeout, nonzero agy exit, not exactly one result event,
#      status other than SUCCESS, empty response, no verdict line,
#      unparsable output, or session settings too large
#   5  the worktree changed during the run
#
# Read-only layers: session-only --settings with deny rules for writes,
# commands, MCP tools and web access (the user's saved rules are carried
# over); default agent mode with request-review; no non-workspace access;
# slash-command expansion disabled; never --dangerously-skip-permissions;
# and a worktree fingerprint before and after the run as the backstop.
# The runner passes no --model and no --effort: agy's own settings apply.
# It writes nothing under ~/.gemini and nothing inside the worktree.
# =============================================================================

set -euo pipefail

readonly AGY_INSTALL_HINT="Install: curl -fsSL https://antigravity.google/cli/install.sh | bash \
(or rebuild with ./setup.sh --agy)"
readonly AGY_SIGNIN_HINT="Sign in: run 'agy' once and complete the Google sign-in, \
or export GEMINI_API_KEY"
readonly AGY_PROBE_TIMEOUT=20
readonly AGY_DEFAULT_TIMEOUT=1800
readonly AGY_SETTINGS_MAX_BYTES=102400
readonly AGY_STDERR_TAIL=40
readonly AGY_DENY_RULES='["write_file(*)","command(*)","mcp(*)","read_url(*)","execute_url(*)"]'

export GIT_OPTIONAL_LOCKS=0

TMP_DIR=""
META_FILE=""
AUTH=""
MODEL_LABEL="default"

# Print a diagnostic to stderr.
err() {
    echo "review-agy: $*" >&2
}

cleanup() {
    if [[ -n "$TMP_DIR" ]] && [[ -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT

usage_error() {
    err "$1"
    err "usage: review-agy.sh --probe"
    err "       review-agy.sh --worktree <dir> --prompt-file <file> [--meta-file <file>]" \
        "[--timeout <seconds>]"
    exit 2
}

# Write the run metadata when --meta-file was given.
# Usage: write_meta <status> <conversation_id> <worktree_unchanged_bool>
write_meta() {
    [[ -n "$META_FILE" ]] || return 0
    jq -n --arg auth "${AUTH:-}" --arg model "$MODEL_LABEL" --arg status "$1" \
        --arg conversation_id "$2" --argjson unchanged "$3" '
        {reviewer: "agy", auth: $auth, model: $model, effort: "default",
         status: $status, conversation_id: $conversation_id,
         worktree_unchanged: $unchanged}' > "$META_FILE" ||
        err "could not write metadata to ${META_FILE}"
}

# Print the agy binary path: agy on PATH, else ~/.local/bin/agy.
resolve_agy() {
    local found
    found="$(command -v agy 2>/dev/null || true)"
    if [[ -n "$found" ]]; then
        printf '%s\n' "$found"
    elif [[ -x "${HOME}/.local/bin/agy" ]]; then
        printf '%s\n' "${HOME}/.local/bin/agy"
    else
        return 1
    fi
}

# Availability probe: sets AUTH to account or api-key, or returns 1.
# A headless run is never started unsigned (it waits ~61 s for OAuth).
probe_auth() {
    local agy_bin="$1" out_file err_file rc=0
    out_file="${TMP_DIR}/probe.out"
    err_file="${TMP_DIR}/probe.err"
    timeout "$AGY_PROBE_TIMEOUT" "$agy_bin" models < /dev/null > "$out_file" 2> "$err_file" ||
        rc=$?
    if [[ "$rc" -eq 0 ]] && grep -q '[^[:space:]]' "$out_file" &&
        ! grep -qi 'sign in' < <(cat "$out_file" "$err_file"); then
        AUTH="account"
        return 0
    fi
    if [[ -n "${GEMINI_API_KEY:-}" ]]; then
        AUTH="api-key"
        return 0
    fi
    return 1
}

# Print the worktree fingerprint: HEAD, refs, status, tracked and staged
# diffs, untracked file contents and the set of ignored entries. Content
# inside already-ignored paths is not hashed (unbounded); the deny rules
# cover that case.
fingerprint() {
    local wt="$1" path
    printf 'head %s\n' "$(git -C "$wt" rev-parse --verify -q HEAD || echo none)"
    git -C "$wt" for-each-ref --format='ref %(refname) %(objectname)'
    printf 'status-sha %s\n' "$(git -C "$wt" status --porcelain=v1 -z --untracked-files=all |
        sha256sum | cut -d' ' -f1)"
    git -C "$wt" status --porcelain=v1 -z --untracked-files=all | tr '\0' '\n' | sed 's/^/status /'
    if git -C "$wt" rev-parse --verify -q HEAD > /dev/null; then
        printf 'worktree-diff %s\n' "$(git -C "$wt" diff --binary HEAD | sha256sum | cut -d' ' -f1)"
    fi
    printf 'index-diff %s\n' "$(git -C "$wt" diff --cached --binary | sha256sum | cut -d' ' -f1)"
    while IFS= read -r -d '' path; do
        if [[ -L "${wt}/${path}" ]]; then
            printf 'untracked %q link:%s\n' "$path" "$(readlink "${wt}/${path}")"
        elif [[ -f "${wt}/${path}" ]]; then
            printf 'untracked %q %s\n' "$path" "$(sha256sum < "${wt}/${path}" | cut -d' ' -f1)"
        else
            printf 'untracked %q other\n' "$path"
        fi
    done < <(git -C "$wt" ls-files -z --others --exclude-standard)
    printf 'ignored-sha %s\n' "$(git -C "$wt" status --porcelain=v1 -z --ignored=traditional \
        --untracked-files=normal | sha256sum | cut -d' ' -f1)"
    git -C "$wt" status --porcelain=v1 -z --ignored=traditional --untracked-files=normal |
        tr '\0' '\n' | sed -n 's/^!! /ignored /p'
}

# Build the session-only settings object from the user's saved settings.
# Usage: build_settings <provider>     (provider: gemini or empty)
build_settings() {
    local provider="$1" user_settings="{}" saved="${HOME}/.gemini/antigravity-cli/settings.json"
    if [[ -f "$saved" ]] && [[ -r "$saved" ]] &&
        jq -e 'type == "object"' "$saved" > /dev/null 2>&1; then
        user_settings="$(jq -c . "$saved")"
    fi
    jq -nc --argjson user "$user_settings" --arg provider "$provider" \
        --argjson deny_rules "$AGY_DENY_RULES" '
        ($user.permissions // {} | if type == "object" then . else {} end) as $p |
        def rules($v): ($v // []) | if type == "array" then map(strings) else [] end;
        {
            agentMode: "",
            toolPermission: "request-review",
            allowNonWorkspaceAccess: false,
            artifactReviewPolicy: "always-proceed",
            disableSlashCommands: true,
            permissions: {
                allow: rules($p.allow),
                ask: rules($p.ask),
                deny: (rules($p.deny) + $deny_rules | unique)
            }
        } + (if $provider == "gemini" then {modelProvider: "gemini"} else {} end)'
}

# Record the saved model label as configured (unverified), else default.
resolve_model_label() {
    local saved="${HOME}/.gemini/antigravity-cli/settings.json" label=""
    if [[ -f "$saved" ]]; then
        label="$(jq -r 'if type == "object" then (.model // "" | strings) else "" end' \
            "$saved" 2> /dev/null || true)"
    fi
    if [[ -n "$label" ]]; then
        MODEL_LABEL="${label} (configured)"
    else
        MODEL_LABEL="default"
    fi
}

# Report a failed run (exit 4) with the reason, the error field and the tail
# of agy's stderr.
fail_run() {
    local reason="$1" status="$2" conversation_id="$3" error_field="$4"
    write_meta "$status" "$conversation_id" true
    err "the Antigravity CLI review run failed: ${reason}"
    if [[ -n "$error_field" ]]; then
        err "error: ${error_field}"
    fi
    if [[ -s "${TMP_DIR}/agy.err" ]]; then
        err "last ${AGY_STDERR_TAIL} lines of agy stderr:"
        tail -n "$AGY_STDERR_TAIL" "${TMP_DIR}/agy.err" >&2
    fi
    exit 4
}

main() {
    local probe_only=false worktree="" prompt_file="" timeout_s="$AGY_DEFAULT_TIMEOUT"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --probe) probe_only=true; shift ;;
            --worktree | --prompt-file | --meta-file | --timeout)
                [[ $# -ge 2 ]] && [[ -n "$2" ]] || usage_error "$1 requires a value"
                case "$1" in
                    --worktree) worktree="$2" ;;
                    --prompt-file) prompt_file="$2" ;;
                    --meta-file) META_FILE="$2" ;;
                    --timeout) timeout_s="$2" ;;
                esac
                shift 2
                ;;
            *) usage_error "unknown option: $1" ;;
        esac
    done
    if [[ "$probe_only" != true ]]; then
        [[ -n "$worktree" ]] || usage_error "--worktree is required"
        [[ -n "$prompt_file" ]] || usage_error "--prompt-file is required"
        [[ "$timeout_s" =~ ^[1-9][0-9]*$ ]] || usage_error "--timeout must be a positive integer"
    fi

    local tool
    for tool in jq git timeout sha256sum; do
        if ! command -v "$tool" &> /dev/null; then
            err "${tool} not found; the Antigravity CLI reviewer needs" \
                "jq, git, timeout and sha256sum"
            exit 3
        fi
    done

    if [[ "$probe_only" != true ]]; then
        [[ -f "$prompt_file" ]] && [[ -r "$prompt_file" ]] ||
            usage_error "prompt file not readable: ${prompt_file}"
        [[ -d "$worktree" ]] &&
            [[ "$(git -C "$worktree" rev-parse --is-inside-work-tree 2> /dev/null)" == true ]] ||
            usage_error "not a git worktree: ${worktree}"
        worktree="$(git -C "$worktree" rev-parse --show-toplevel)"
        if [[ -n "$META_FILE" ]]; then
            local meta_dir
            meta_dir="$(cd "$(dirname "$META_FILE")" 2> /dev/null && pwd -P)" ||
                usage_error "meta file directory does not exist: ${META_FILE}"
            case "${meta_dir}/" in
                "${worktree}/"*) usage_error "--meta-file must lie outside the worktree" ;;
            esac
            META_FILE="${meta_dir}/$(basename "$META_FILE")"
        fi
    fi

    local agy_bin
    if ! agy_bin="$(resolve_agy)"; then
        err "Antigravity CLI is not installed. ${AGY_INSTALL_HINT}"
        write_meta "UNAVAILABLE" "" true
        exit 3
    fi

    TMP_DIR="$(mktemp -d)"
    if [[ "$probe_only" != true ]]; then
        local tmp_real
        tmp_real="$(cd "$TMP_DIR" && pwd -P)"
        case "${tmp_real}/" in
            "${worktree}/"*)
                usage_error "the temporary directory lies inside the worktree; set TMPDIR elsewhere"
                ;;
        esac
    fi

    if ! probe_auth "$agy_bin"; then
        err "Antigravity CLI is not signed in and GEMINI_API_KEY is not set. ${AGY_SIGNIN_HINT}"
        write_meta "UNAVAILABLE" "" true
        exit 3
    fi
    if [[ "$probe_only" == true ]]; then
        echo "auth=${AUTH}"
        exit 0
    fi

    resolve_model_label
    local provider="" settings_json
    [[ "$AUTH" != "api-key" ]] || provider="gemini"
    settings_json="$(build_settings "$provider")"
    if [[ "${#settings_json}" -gt "$AGY_SETTINGS_MAX_BYTES" ]]; then
        fail_run "settings too large (${#settings_json} bytes; limit ${AGY_SETTINGS_MAX_BYTES})" \
            "NO_RESULT" "" ""
    fi

    fingerprint "$worktree" > "${TMP_DIR}/before"
    jq -nc --rawfile p "$prompt_file" '{event: "user", message: {content: $p}}' \
        > "${TMP_DIR}/input.ndjson"

    local rc=0
    (
        cd "$worktree" &&
            timeout --kill-after=30 "$timeout_s" "$agy_bin" \
                --input-format stream-json --output-format stream-json \
                --disable-slash-commands --settings "$settings_json" \
                < "${TMP_DIR}/input.ndjson" > "${TMP_DIR}/agy.out" 2> "${TMP_DIR}/agy.err"
    ) || rc=$?

    fingerprint "$worktree" > "${TMP_DIR}/after"
    if ! cmp -s "${TMP_DIR}/before" "${TMP_DIR}/after"; then
        write_meta "WORKTREE_CHANGED" "" false
        err "worktree changed during the review run"
        err "changed fingerprint entries (- before, + after):"
        diff "${TMP_DIR}/before" "${TMP_DIR}/after" | sed -n 's/^\([<>]\) /\1 /p' |
            sed 's/^</-/; s/^>/+/' >&2 || true
        err "nothing was reverted; inspect git status and the listed paths before continuing"
        exit 5
    fi

    if [[ "$rc" -eq 124 ]] || [[ "$rc" -eq 137 ]]; then
        fail_run "timed out after ${timeout_s}s" "TIMEOUT" "" ""
    fi

    local results count
    results="$(jq -Rc 'fromjson? | select(type == "object" and .event == "result")' \
        "${TMP_DIR}/agy.out" 2> /dev/null || true)"
    count="$(grep -c . <<< "$results" || true)"
    if [[ "$count" -ne 1 ]]; then
        fail_run "expected exactly one result event, got ${count}" "NO_RESULT" "" ""
    fi

    local status conversation_id error_field
    status="$(jq -r '.result.status // "" | strings' <<< "$results")"
    conversation_id="$(jq -r '.result.conversation_id // "" | strings' <<< "$results")"
    error_field="$(jq -r '.result.error // "" | strings' <<< "$results")"
    if [[ "$rc" -ne 0 ]]; then
        fail_run "agy exited ${rc}" "ERROR" "$conversation_id" "$error_field"
    fi
    if [[ "$status" != "SUCCESS" ]]; then
        fail_run "result status is '${status:-missing}', not SUCCESS" "${status:-NO_RESULT}" \
            "$conversation_id" "$error_field"
    fi
    if ! jq -e '.result.response | strings | test("\\S")' <<< "$results" > /dev/null; then
        fail_run "empty response" "NO_RESULT" "$conversation_id" "$error_field"
    fi
    if ! jq -e '.result.response | test("Overall[*: ]*(APPROVE|REQUEST_CHANGES|COMMENT)")' \
        <<< "$results" > /dev/null; then
        fail_run "no verdict line (Overall: APPROVE, REQUEST_CHANGES or COMMENT)" "NO_RESULT" \
            "$conversation_id" "$error_field"
    fi

    write_meta "SUCCESS" "$conversation_id" true
    jq -j '.result.response' <<< "$results"
}

main "$@"
