#!/bin/bash
# =============================================================================
# Antigravity CLI (agy) external reviewer runner (#336)
# =============================================================================
# Runs `agy` headlessly as the /review external reviewer and reports a review
# only when the run is proven successful and nothing changed inside the
# reviewed worktree or its git directories. Anything else is a failed run
# that never yields a review.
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
#      jq / git / timeout / sha256sum / find missing
#   4  run failed: timeout, nonzero agy exit, not exactly one init event with
#      permission_mode request-review, not exactly one result event, status
#      other than SUCCESS, empty response, no complete verdict line,
#      unparsable output, settings too large, an invalid review
#      configuration, init.model differing from the requested model, or the
#      change scan could not complete
#   5  something changed inside the reviewed worktree or its git directories
#
# What is enforced, and by whom:
# - agy's own permission rules, passed as session-only --settings: deny rules
#   for file writes, commands, MCP tools and web access (the user's saved
#   rules are carried over), default agent mode with request-review, no
#   non-workspace access, slash-command expansion disabled; never
#   --dangerously-skip-permissions. These are documented-only (unverified).
# - The runner's own detection, independent of agy: (1) a git fingerprint
#   before and after the run (HEAD, refs, status, tracked and staged diffs,
#   untracked file contents, the set of ignored entries), and (2) a metadata
#   scan: a marker file is created outside the worktree just before the run,
#   and every file or directory under the worktree and its git directories
#   (--absolute-git-dir and --git-common-dir) whose status-change time is
#   newer than the marker is a change. This sees content changes to ignored
#   files, .git/config and other git-internal writes, and deletions (through
#   the parent directory's ctime); ctime cannot be set back by an
#   unprivileged process. It does not see anything outside those trees:
#   writes to other paths and network access are prevented only by agy's
#   permission rules. Any other process touching those trees during the run
#   (for example an editor's git integration) also makes the run fail.
# Model and effort come only from .tarnished/review-agy.json in the reviewed
# worktree (validated: model a plain id, effort none|low|medium|high|xhigh|max;
# never eval'd). Without the file, or for an unset value, nothing is passed for
# that value and agy's own setting applies (model recorded as "<label>
# (configured)" or "default", effort as "inherited"). An invalid or rejected
# value, or an init.model that differs from the requested model, is a failed
# run (exit 4); the runner never falls back to another model. It writes nothing
# under ~/.gemini and nothing inside the worktree or its git directories.
# =============================================================================

set -euo pipefail

readonly AGY_INSTALL_HINT="Install: curl -fsSL https://antigravity.google/cli/install.sh | bash \
(or rebuild with ./setup.sh --agy)"
readonly AGY_SIGNIN_HINT="Sign in: run 'agy' once and complete the Google sign-in, \
or export GEMINI_API_KEY"
# Probe deadlines. The _REVIEW_AGY_* variables are a test seam only, not a
# user-facing setting.
readonly AGY_PROBE_TIMEOUT="${_REVIEW_AGY_PROBE_TIMEOUT:-20}"
readonly AGY_PROBE_KILL_AFTER="${_REVIEW_AGY_PROBE_KILL_AFTER:-5}"
readonly AGY_DEFAULT_TIMEOUT=1800
readonly AGY_SETTINGS_MAX_BYTES=102400
readonly AGY_STDERR_TAIL=40
readonly AGY_CHANGE_LIST_MAX=20
readonly AGY_DENY_RULES='["write_file(*)","command(*)","mcp(*)","read_url(*)","execute_url(*)"]'
readonly AGY_PERMISSION_MODE="request-review"
# The external-review model and effort (#339), relative to the worktree root.
readonly AGY_REVIEW_CONFIG=".tarnished/review-agy.json"
readonly AGY_REVIEW_CONFIG_MAX_BYTES=4096
readonly AGY_MODEL_PATTERN='^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$'
readonly -a AGY_EFFORT_VALUES=(none low medium high xhigh max)
# A complete verdict line: apart from optional Markdown emphasis and
# surrounding whitespace, exactly "Overall: <one value>".
readonly AGY_VERDICT_LINE='^\s*[*_]*\s*Overall\s*[*_]*\s*:\s*[*_]*\s*'\
'(APPROVE|REQUEST_CHANGES|COMMENT)\s*[*_]*\s*$'

export GIT_OPTIONAL_LOCKS=0

TMP_DIR=""
META_FILE=""
MARKER=""
AUTH=""
MODEL_LABEL="default"
EFFORT_LABEL="inherited"
REVIEW_MODEL=""
REVIEW_EFFORT=""
# absent | unreadable | valid | invalid; empty until the configuration is read.
CONFIG_STATE=""
CONFIG_REASON=""
MODEL_CONFIRMED=false
SCAN_ROOTS=()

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

# True when <path> equals or lies under <root>.
path_under() {
    [[ "$1/" == "$2/"* ]]
}

# Write the run metadata when --meta-file was given: to a temporary file in
# the same directory, then renamed over the destination with mv -T, so a
# destination symlink is replaced, never followed.
# Usage: write_meta <status> <conversation_id> <worktree_unchanged_bool>
write_meta() {
    [[ -n "$META_FILE" ]] || return 0
    local temp
    if ! temp="$(mktemp "$(dirname "$META_FILE")/.review-agy-meta.XXXXXX")"; then
        err "could not write metadata to ${META_FILE}"
        return 0
    fi
    if ! jq -n --arg auth "${AUTH:-}" --arg model "$MODEL_LABEL" --arg effort "$EFFORT_LABEL" \
        --arg config "$CONFIG_STATE" --argjson confirmed "$MODEL_CONFIRMED" --arg status "$1" \
        --arg conversation_id "$2" --argjson unchanged "$3" '
        {reviewer: "agy", auth: $auth, model: $model, effort: $effort, config: $config,
         model_confirmed: ($confirmed and $status == "SUCCESS"),
         status: $status, conversation_id: $conversation_id,
         worktree_unchanged: $unchanged}' > "$temp" || ! mv -fT "$temp" "$META_FILE"; then
        rm -f "$temp"
        err "could not write metadata to ${META_FILE}"
    fi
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
# A headless run is never started unsigned (it waits ~61 s for OAuth). The
# probe is bounded: SIGTERM at the timeout, SIGKILL after the grace period.
probe_auth() {
    local agy_bin="$1" out_file err_file rc=0
    out_file="${TMP_DIR}/probe.out"
    err_file="${TMP_DIR}/probe.err"
    timeout --kill-after="$AGY_PROBE_KILL_AFTER" "$AGY_PROBE_TIMEOUT" "$agy_bin" models \
        < /dev/null > "$out_file" 2> "$err_file" || rc=$?
    if [[ "$rc" -eq 0 ]] && grep -q '[^[:space:]]' "$out_file" &&
        ! grep -qi 'sign in' < <(cat "$out_file" "$err_file"); then
        AUTH="account"
        return 0
    fi
    if [[ "$rc" -eq 124 ]] || [[ "$rc" -eq 137 ]]; then
        err "agy models did not finish within ${AGY_PROBE_TIMEOUT}s"
    fi
    if [[ -n "${GEMINI_API_KEY:-}" ]]; then
        AUTH="api-key"
        return 0
    fi
    return 1
}

# Print the worktree fingerprint: HEAD, refs, status, tracked and staged
# diffs, untracked file contents and the set of ignored entries. Content
# inside already-ignored paths is not hashed here; the metadata scan
# (changed_paths) covers it.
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

# Set SCAN_ROOTS: the worktree and its git directories (for a linked
# worktree the git dirs lie outside the worktree path), without nesting.
resolve_scan_roots() {
    local wt="$1" git_dir common_dir root kept
    git_dir="$(git -C "$wt" rev-parse --absolute-git-dir)"
    common_dir="$(cd "$wt" && cd "$(git rev-parse --git-common-dir)" && pwd -P)"
    git_dir="$(cd "$git_dir" && pwd -P)"
    SCAN_ROOTS=("$wt")
    for root in "$common_dir" "$git_dir"; do
        kept=true
        local existing
        for existing in "${SCAN_ROOTS[@]}"; do
            path_under "$root" "$existing" && kept=false
        done
        [[ "$kept" != true ]] || SCAN_ROOTS+=("$root")
    done
}

# Create the change-scan marker outside the scanned trees and wait until the
# filesystem clock has moved past its timestamp, so that any later change
# gets a strictly newer ctime even where timestamps are coarse-grained.
# Sets MARKER, or returns 1.
create_marker() {
    local marker="${TMP_DIR}/marker" tick="${TMP_DIR}/marker-tick" i
    : > "$marker" || return 1
    for ((i = 0; i < 200; i++)); do
        touch "$tick" || return 1
        if [[ -n "$(find "$tick" -newer "$marker" -print)" ]]; then
            MARKER="$marker"
            return 0
        fi
        sleep 0.01
    done
    return 1
}

# Write to <out> every path under SCAN_ROOTS (files and directories) whose
# status-change time is newer than MARKER. Returns 1 when a scan failed
# (for example an unreadable directory), so the result is incomplete.
changed_paths() {
    local out="$1" root rc=0
    : > "$out"
    for root in "${SCAN_ROOTS[@]}"; do
        find "$root" -cnewer "$MARKER" -print >> "$out" 2>> "${TMP_DIR}/scan.err" || rc=1
    done
    return "$rc"
}

# Fail the run with exit 5 (changed) or exit 4 (scan incomplete) unless the
# metadata scan finds nothing and, when <check_fingerprint> is true, the git
# fingerprint is unchanged.
# Usage: verify_unchanged <check_fingerprint_bool>
verify_unchanged() {
    local changes="${TMP_DIR}/changes"
    if ! changed_paths "$changes"; then
        write_meta "NO_RESULT" "" false
        err "the Antigravity CLI review run failed: the change scan of the worktree and" \
            "its git directories could not complete:"
        tail -n "$AGY_CHANGE_LIST_MAX" "${TMP_DIR}/scan.err" >&2
        exit 4
    fi
    local fingerprint_changed=false
    if [[ "$1" == true ]]; then
        fingerprint "${SCAN_ROOTS[0]}" > "${TMP_DIR}/after"
        cmp -s "${TMP_DIR}/before" "${TMP_DIR}/after" || fingerprint_changed=true
    fi
    if [[ ! -s "$changes" ]] && [[ "$fingerprint_changed" != true ]]; then
        return 0
    fi
    write_meta "WORKTREE_CHANGED" "" false
    err "worktree changed during the review run"
    if [[ -s "$changes" ]]; then
        local total
        total="$(wc -l < "$changes")"
        err "changed paths (${total}; first ${AGY_CHANGE_LIST_MAX} shown):"
        LC_ALL=C sort "$changes" | head -n "$AGY_CHANGE_LIST_MAX" | sed 's/^/  /' >&2
    fi
    if [[ "$fingerprint_changed" == true ]]; then
        err "changed fingerprint entries (- before, + after):"
        diff "${TMP_DIR}/before" "${TMP_DIR}/after" | sed -n 's/^\([<>]\) /\1 /p' |
            sed 's/^</-/; s/^>/+/' >&2 || true
    fi
    err "nothing was reverted; inspect git status and the listed paths before continuing"
    exit 5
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

# True when <value> is one of AGY_EFFORT_VALUES.
is_effort_value() {
    local value
    for value in "${AGY_EFFORT_VALUES[@]}"; do
        [[ "$1" != "$value" ]] || return 0
    done
    return 1
}

# Mark the review configuration invalid with <reason> and return 1.
config_invalid() {
    CONFIG_STATE="invalid"
    CONFIG_REASON="$1"
    return 1
}

# Read and validate <worktree>/.tarnished/review-agy.json (#339). Sets
# REVIEW_MODEL, REVIEW_EFFORT (empty = unset) and CONFIG_STATE (absent,
# unreadable or valid), or returns 1 with CONFIG_STATE invalid and
# CONFIG_REASON set. The values become agy arguments, so they are checked as
# plain tokens twice (jq, then bash), never eval'd and never printed here.
resolve_review_config() {
    local dir="$1/.tarnished" file="$1/${AGY_REVIEW_CONFIG}" size efforts_json out
    REVIEW_MODEL=""
    REVIEW_EFFORT=""
    CONFIG_REASON=""
    CONFIG_STATE="absent"
    # The parent is checked first: a dangling .tarnished symlink, or one to a
    # directory without the file, is invalid rather than absent.
    if [[ -L "$dir" ]]; then
        config_invalid "symlinks are not allowed for the file or its .tarnished directory"
        return 1
    fi
    [[ -e "$file" || -L "$file" ]] || return 0
    if [[ -L "$file" ]]; then
        config_invalid "symlinks are not allowed for the file or its .tarnished directory"
        return 1
    fi
    [[ -f "$file" ]] || { config_invalid "not a regular file"; return 1; }
    if [[ ! -r "$file" ]] || ! size="$(wc -c < "$file" 2> /dev/null)"; then
        CONFIG_STATE="unreadable"
        err "warning: cannot read ${file}; agy's own model and effort apply"
        return 0
    fi
    size="${size//[[:space:]]/}"
    if [[ "$size" -gt "$AGY_REVIEW_CONFIG_MAX_BYTES" ]]; then
        config_invalid "larger than ${AGY_REVIEW_CONFIG_MAX_BYTES} bytes"
        return 1
    fi
    efforts_json="$(printf '%s\n' "${AGY_EFFORT_VALUES[@]}" | jq -Rnc '[inputs]')"
    # \A and \z, not ^ and $: in jq's regex $ also matches before a final
    # newline, which would let "id\n" through.
    if ! out="$(jq -rs --argjson efforts "$efforts_json" '
        def plain: type == "string" and test("\\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\\z");
        if length != 1 then "error\u001fexpected exactly one JSON value"
        elif (.[0] | type) != "object" then "error\u001fthe top-level value is not an object"
        else .[0] as $c
            | ([$c | keys[] | select(. != "$comment" and . != "model" and . != "effort")]
                | length) as $unknown
            | if $unknown > 0 then
                "error\u001f\($unknown) unknown key(s); allowed: $comment, model, effort"
            elif ($c | has("$comment")) and ($c["$comment"] | type) != "string" then
                "error\u001f$comment is not a string"
            elif $c.model != null and ($c.model | plain | not) then
                "error\u001fmodel is not a plain model id"
            elif $c.effort != null and ($c.effort as $e | $efforts | index([$e]) == null) then
                "error\u001feffort is not one of \($efforts | join(", "))"
            else "ok\u001f\($c.model // "")\u001f\($c.effort // "")"
            end
        end' "$file" 2> /dev/null)"; then
        config_invalid "not valid JSON"
        return 1
    fi
    local kind model="" effort=""
    IFS=$'\x1f' read -r kind model effort <<< "$out" || true
    if [[ "$kind" != "ok" ]]; then
        config_invalid "${model:-invalid content}"
        return 1
    fi
    if [[ -n "$model" ]] && [[ ! "$model" =~ $AGY_MODEL_PATTERN ]]; then
        config_invalid "model is not a plain model id"
        return 1
    fi
    if [[ -n "$effort" ]] && ! is_effort_value "$effort"; then
        config_invalid "effort is not one of ${AGY_EFFORT_VALUES[*]}"
        return 1
    fi
    # A model id whose last "-" segment names an effort must agree with it.
    if [[ -n "$effort" ]] && [[ "$model" == *-* ]] && is_effort_value "${model##*-}" &&
        [[ "${model##*-}" != "$effort" ]]; then
        config_invalid "the effort named by the model id differs from effort"
        return 1
    fi
    REVIEW_MODEL="$model"
    REVIEW_EFFORT="$effort"
    CONFIG_STATE="valid"
}

# Report a failed run (exit 4) with the reason, the error field and the tail
# of agy's stderr. Once the run has started, the change scan runs again
# after the metadata is written, so it is the last check.
fail_run() {
    local reason="$1" status="$2" conversation_id="$3" error_field="$4"
    write_meta "$status" "$conversation_id" true
    [[ -z "$MARKER" ]] || verify_unchanged false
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

# Print the lines of agy's stdout that are JSON objects with .event == <name>.
events_named() {
    jq -Rc --arg name "$1" 'fromjson? | select(type == "object" and .event == $name)' \
        "${TMP_DIR}/agy.out" 2> /dev/null || true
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
    for tool in jq git timeout sha256sum find; do
        if ! command -v "$tool" &> /dev/null; then
            err "${tool} not found; the Antigravity CLI reviewer needs" \
                "jq, git, timeout, sha256sum and find"
            exit 3
        fi
    done

    if [[ "$probe_only" != true ]]; then
        [[ -f "$prompt_file" ]] && [[ -r "$prompt_file" ]] ||
            usage_error "prompt file not readable: ${prompt_file}"
        [[ -d "$worktree" ]] &&
            [[ "$(git -C "$worktree" rev-parse --is-inside-work-tree 2> /dev/null)" == true ]] ||
            usage_error "not a git worktree: ${worktree}"
        worktree="$(cd "$(git -C "$worktree" rev-parse --show-toplevel)" && pwd -P)"
        resolve_scan_roots "$worktree"
        if [[ -n "$META_FILE" ]]; then
            [[ ! -L "$META_FILE" ]] || usage_error "--meta-file must not be a symlink"
            [[ ! -e "$META_FILE" || -f "$META_FILE" ]] ||
                usage_error "--meta-file is not a regular file: ${META_FILE}"
            local meta_dir root
            meta_dir="$(cd "$(dirname "$META_FILE")" 2> /dev/null && pwd -P)" ||
                usage_error "meta file directory does not exist: ${META_FILE}"
            for root in "${SCAN_ROOTS[@]}"; do
                ! path_under "$meta_dir" "$root" ||
                    usage_error "--meta-file must lie outside the worktree and its git directories"
            done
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
        local tmp_real root
        tmp_real="$(cd "$TMP_DIR" && pwd -P)"
        for root in "${SCAN_ROOTS[@]}"; do
            ! path_under "$tmp_real" "$root" ||
                usage_error "the temporary directory lies inside the worktree or its git" \
                    "directories; set TMPDIR elsewhere"
        done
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
    if ! resolve_review_config "$worktree"; then
        fail_run "invalid review configuration ${worktree}/${AGY_REVIEW_CONFIG}: ${CONFIG_REASON}" \
            "CONFIG_INVALID" "" ""
    fi
    [[ -z "$REVIEW_MODEL" ]] || MODEL_LABEL="$REVIEW_MODEL"
    EFFORT_LABEL="${REVIEW_EFFORT:-inherited}"
    local -a model_args=()
    [[ -z "$REVIEW_MODEL" ]] || model_args+=(--model "$REVIEW_MODEL")
    [[ -z "$REVIEW_EFFORT" ]] || model_args+=(--effort "$REVIEW_EFFORT")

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

    # The marker is the last thing created before agy starts; nothing of the
    # runner's touches the scanned trees between here and the scan.
    create_marker || fail_run "could not establish the change-scan marker" "NO_RESULT" "" ""
    local rc=0
    (
        cd "$worktree" &&
            timeout --kill-after=30 "$timeout_s" "$agy_bin" \
                --input-format stream-json --output-format stream-json \
                --disable-slash-commands --settings "$settings_json" "${model_args[@]}" \
                < "${TMP_DIR}/input.ndjson" > "${TMP_DIR}/agy.out" 2> "${TMP_DIR}/agy.err"
    ) || rc=$?

    verify_unchanged true

    if [[ "$rc" -eq 124 ]] || [[ "$rc" -eq 137 ]]; then
        fail_run "timed out after ${timeout_s}s" "TIMEOUT" "" ""
    fi

    local results count
    results="$(events_named result)"
    count="$(grep -c . <<< "$results" || true)"
    if [[ "$count" -ne 1 ]]; then
        fail_run "expected exactly one result event, got ${count}" "NO_RESULT" "" ""
    fi

    local status conversation_id error_field
    status="$(jq -r '.result.status // "" | strings' <<< "$results")"
    conversation_id="$(jq -r '.result.conversation_id // "" | strings' <<< "$results")"
    error_field="$(jq -r '.result.error // "" | strings' <<< "$results")"

    local inits init_count permission_mode
    inits="$(events_named init)"
    init_count="$(grep -c . <<< "$inits" || true)"
    if [[ "$init_count" -ne 1 ]]; then
        local init_reason="expected exactly one init event, got ${init_count}"
        if [[ "$init_count" -eq 0 ]] && [[ "${#model_args[@]}" -gt 0 ]]; then
            init_reason+=" (requested ${model_args[*]} from ${AGY_REVIEW_CONFIG}; check agy models)"
        fi
        fail_run "$init_reason" "ERROR" "$conversation_id" "$error_field"
    fi
    permission_mode="$(jq -r '.init.permission_mode // "" | strings' <<< "$inits")"
    if [[ "$permission_mode" != "$AGY_PERMISSION_MODE" ]]; then
        local reason="init permission_mode is '${permission_mode:-missing}'"
        fail_run "${reason}, not ${AGY_PERMISSION_MODE}" "ERROR" "$conversation_id" "$error_field"
    fi
    # Compared inside jq: command substitution would strip a trailing newline
    # and drop NULs, so "m-1\n" would pass for m-1. The printed value is only
    # a sanitized copy for the message.
    if [[ -n "$REVIEW_MODEL" ]] &&
        ! jq -e --arg model "$REVIEW_MODEL" '.init.model == $model' <<< "$inits" > /dev/null; then
        local init_model
        init_model="$(jq -r '.init.model // "" | strings | .[0:128] | gsub("[^ -~]"; "?")' \
            <<< "$inits")"
        fail_run "init model is '${init_model:-missing}', not the requested '${REVIEW_MODEL}'" \
            "MODEL_MISMATCH" "$conversation_id" "$error_field"
    fi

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
    if ! jq -e --arg re "$AGY_VERDICT_LINE" \
        '.result.response | split("\n") | any(.[]; test($re))' <<< "$results" > /dev/null; then
        fail_run "no complete verdict line (Overall: APPROVE, REQUEST_CHANGES or COMMENT)" \
            "NO_RESULT" "$conversation_id" "$error_field"
    fi

    [[ -z "$REVIEW_MODEL" ]] || MODEL_CONFIRMED=true
    write_meta "SUCCESS" "$conversation_id" true
    # The change scan is the last check, after every write the runner makes.
    verify_unchanged false
    jq -j '.result.response' <<< "$results"
}

main "$@"
