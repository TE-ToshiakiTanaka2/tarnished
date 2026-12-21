#!/usr/bin/env bats

# #336: the Antigravity CLI reviewer runner (.claude/scripts/review-agy.sh).
# A mock `agy` on PATH records its argv, stdin and --settings value, and
# emits scripted stream-json output; the reviewed worktree is a temporary
# git repository. No real agy is ever run. #339: the mock reports the value
# after --model as init.model, as agy does.

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

bats_require_minimum_version 1.5.0

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
RUNNER="${SCRIPT_DIR}/templates/claude/.claude/scripts/review-agy.sh"

setup() {
    SCRATCH="$(mktemp -d)"
    export SCRATCH
    export HOME="$SCRATCH/home"
    export TMPDIR="$SCRATCH/tmp"
    mkdir -p "$HOME" "$TMPDIR" "$SCRATCH/bin"
    unset GEMINI_API_KEY
    export PATH="$SCRATCH/bin:$PATH"

    WT="$SCRATCH/wt"
    git init -q "$WT"
    git -C "$WT" config user.email t@example.com
    git -C "$WT" config user.name t
    printf 'ignored/\n' > "$WT/.gitignore"
    echo one > "$WT/tracked.txt"
    git -C "$WT" add -A
    git -C "$WT" commit -q -m init

    printf 'Review this branch.\n' > "$SCRATCH/prompt.txt"
    _mock_agy "$SCRATCH/bin/agy"
    _behaviour '_result SUCCESS "## Review Summary\n\n**Overall**: APPROVE\n"'
}

teardown() {
    cd /
    case "${SCRATCH:-}" in
        /tmp/*) chmod -R u+w "$SCRATCH" 2>/dev/null || true; rm -rf "$SCRATCH" ;;
    esac
}

# The mock: `agy models` per MOCK_MODELS (ok | signedout | hang, which
# ignores SIGTERM); any other call records argv/stdin/settings, emits the
# init event per MOCK_INIT and then sources $SCRATCH/behaviour.
_mock_agy() {
    cat > "$1" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == models ]]; then
    echo models >> "$SCRATCH/models.log"
    case "${MOCK_MODELS:-ok}" in
        ok) echo "model-a"; echo "model-b" ;;
        hang) trap "" TERM; sleep 30 ;;
        signedout) echo "Error: Please sign in to view available models." >&2; exit 1 ;;
    esac
    exit 0
fi
printf '%s\n' "$@" > "$SCRATCH/argv"
pwd > "$SCRATCH/cwd"
prev=""
model=""
for a in "$@"; do
    [[ "$prev" == --settings ]] && printf '%s' "$a" > "$SCRATCH/settings.json"
    [[ "$prev" == --model ]] && model="$a"
    prev="$a"
done
cat > "$SCRATCH/stdin"
_result() {
    jq -nc --arg s "$1" --arg r "$(printf '%b' "$2")" \
        '{event:"result",result:{conversation_id:"conv-1",status:$s,response:$r,error:"boom"}}'
}
# MOCK_INIT unset: the normal init event; empty: no init event; else verbatim.
if [[ -z "${MOCK_INIT+set}" ]]; then
    jq -nc --arg m "$model" '{event: "init", conversation_id: "conv-1",
        init: ({cwd: "x", permission_mode: "request-review"}
            + (if $m == "" then {} else {model: $m} end))}'
elif [[ -n "$MOCK_INIT" ]]; then
    printf '%s\n' "$MOCK_INIT"
fi
# shellcheck disable=SC1091
source "$SCRATCH/behaviour"
EOF
    chmod +x "$1"
}

_behaviour() {
    printf '%s\n' "$@" > "$SCRATCH/behaviour"
}

_run() {
    run --separate-stderr bash "$RUNNER" --worktree "$WT" --prompt-file "$SCRATCH/prompt.txt" \
        --meta-file "$SCRATCH/meta.json" "$@"
}

_assert_runner_left_worktree() {
    # Whatever happened, the runner itself adds nothing to the worktree.
    run git -C "$WT" status --porcelain --ignored
    assert_output "${1:-}"
}

# --- Probe -------------------------------------------------------------------

@test "probe: no binary anywhere is unavailable (exit 3) with the install hint" {
    rm "$SCRATCH/bin/agy"
    run bash "$RUNNER" --probe
    assert_equal "$status" 3
    assert_output --partial "not installed"
    assert_output --partial "https://antigravity.google/cli/install.sh"
}

@test "probe: signed out without a key is unavailable; with GEMINI_API_KEY it is api-key" {
    MOCK_MODELS=signedout run bash "$RUNNER" --probe
    assert_equal "$status" 3
    assert_output --partial "not signed in"
    assert_output --partial "GEMINI_API_KEY"
    MOCK_MODELS=signedout GEMINI_API_KEY=x run --separate-stderr bash "$RUNNER" --probe
    assert_success
    assert_output "auth=api-key"
}

@test "probe: a model list means account, which wins over GEMINI_API_KEY" {
    run --separate-stderr bash "$RUNNER" --probe
    assert_success
    assert_output "auth=account"
    GEMINI_API_KEY=x run --separate-stderr bash "$RUNNER" --probe
    assert_output "auth=account"
    # The probe never starts a review run.
    [[ ! -e "$SCRATCH/argv" ]]
}

@test "probe: a binary only in ~/.local/bin is found" {
    rm "$SCRATCH/bin/agy"
    mkdir -p "$HOME/.local/bin"
    _mock_agy "$HOME/.local/bin/agy"
    run --separate-stderr bash "$RUNNER" --probe
    assert_success
    assert_output "auth=account"
}

@test "probe: a TERM-ignoring agy models is killed at the deadline" {
    local start="$SECONDS"
    MOCK_MODELS=hang _REVIEW_AGY_PROBE_TIMEOUT=1 _REVIEW_AGY_PROBE_KILL_AFTER=1 \
        run --separate-stderr bash "$RUNNER" --probe
    assert_equal "$status" 3
    [[ "$stderr" == *"agy models did not finish within 1s"* ]]
    [[ $((SECONDS - start)) -lt 10 ]]
    # With a key the api-key path still applies after the forced kill.
    MOCK_MODELS=hang GEMINI_API_KEY=x _REVIEW_AGY_PROBE_TIMEOUT=1 _REVIEW_AGY_PROBE_KILL_AFTER=1 \
        run --separate-stderr bash "$RUNNER" --probe
    assert_success
    assert_output "auth=api-key"
}

@test "missing jq is unavailable (exit 3)" {
    local tool
    mkdir -p "$SCRATCH/minbin"
    for tool in bash git timeout sha256sum cat mktemp rm dirname; do
        ln -s "$(command -v "$tool")" "$SCRATCH/minbin/$tool"
    done
    cp "$SCRATCH/bin/agy" "$SCRATCH/minbin/agy"
    PATH="$SCRATCH/minbin" run bash "$RUNNER" --probe
    assert_equal "$status" 3
    assert_output --partial "jq not found"
}

# --- Invocation --------------------------------------------------------------

@test "run: argv uses stream-json, disables slash commands and passes no model or mode" {
    _run
    assert_success
    run cat "$SCRATCH/argv"
    assert_output $'--input-format\nstream-json\n--output-format\nstream-json\n--disable-slash-commands\n--settings\n'"$(cat "$SCRATCH/settings.json")"
    local forbidden
    for forbidden in -p --print --prompt --mode --model --effort --dangerously-skip-permissions \
        --sandbox --add-dir --agent; do
        if grep -qxF -- "$forbidden" "$SCRATCH/argv"; then
            echo "forbidden flag $forbidden" >&2
            return 1
        fi
    done
    assert_equal "$(cat "$SCRATCH/cwd")" "$WT"
}

@test "run: session settings carry the deny rules and the user's saved rules, file untouched" {
    mkdir -p "$HOME/.gemini/antigravity-cli"
    cat > "$HOME/.gemini/antigravity-cli/settings.json" <<'EOF'
{"agentMode":"auto","model":"Some Label","permissions":{"allow":["command(touch)"],"ask":["read_url(*)"],"deny":["read_file(secret.txt)"]}}
EOF
    cp "$HOME/.gemini/antigravity-cli/settings.json" "$SCRATCH/saved.before"
    _run
    assert_success
    local s="$SCRATCH/settings.json"
    assert_equal "$(jq -r '.agentMode' "$s")" ""
    assert_equal "$(jq -r '.toolPermission' "$s")" "request-review"
    assert_equal "$(jq -r '.allowNonWorkspaceAccess' "$s")" "false"
    assert_equal "$(jq -r '.artifactReviewPolicy' "$s")" "always-proceed"
    assert_equal "$(jq -r '.disableSlashCommands' "$s")" "true"
    assert_equal "$(jq -c '.permissions.allow' "$s")" '["command(touch)"]'
    assert_equal "$(jq -c '.permissions.ask' "$s")" '["read_url(*)"]'
    local rule
    for rule in 'write_file(*)' 'command(*)' 'mcp(*)' 'read_url(*)' 'execute_url(*)' 'read_file(secret.txt)'; do
        jq -e --arg r "$rule" '.permissions.deny | index($r) != null' "$s" > /dev/null
    done
    assert_equal "$(jq -r 'has("modelProvider")' "$s")" "false"
    cmp "$SCRATCH/saved.before" "$HOME/.gemini/antigravity-cli/settings.json"
    # The configured model label is recorded, never passed.
    assert_equal "$(jq -r '.model' "$SCRATCH/meta.json")" "Some Label (configured)"
}

@test "run: modelProvider is set only on the api-key path" {
    MOCK_MODELS=signedout GEMINI_API_KEY=x _run
    assert_success
    assert_equal "$(jq -r '.modelProvider' "$SCRATCH/settings.json")" "gemini"
    assert_equal "$(jq -r '.auth' "$SCRATCH/meta.json")" "api-key"
}

@test "run: invalid saved settings give no user rules and stay untouched" {
    mkdir -p "$HOME/.gemini/antigravity-cli"
    printf '{not json' > "$HOME/.gemini/antigravity-cli/settings.json"
    _run
    assert_success
    assert_equal "$(jq -c '.permissions.allow' "$SCRATCH/settings.json")" '[]'
    assert_equal "$(cat "$HOME/.gemini/antigravity-cli/settings.json")" '{not json'
}

@test "run: stdin is exactly one JSON line carrying the prompt byte for byte" {
    # ~300 KB with quotes, backslashes, newlines and a leading slash.
    {
        printf '/review "quoted" \\back\\slash\n'
        local i
        for i in $(seq 1 3000); do
            printf 'line %d: "q" \\ \t tab and some padding text to grow the prompt.......\n' "$i"
        done
    } > "$SCRATCH/prompt.txt"
    [[ "$(stat -c %s "$SCRATCH/prompt.txt")" -gt 200000 ]]
    _run
    assert_success
    [[ "$(wc -l < "$SCRATCH/stdin")" -eq 1 ]]
    assert_equal "$(jq -r '.event' "$SCRATCH/stdin")" "user"
    jq -j '.message.content' "$SCRATCH/stdin" | cmp - "$SCRATCH/prompt.txt"
}

@test "run: success prints exactly the response and writes the metadata" {
    _run
    assert_success
    assert_output "$(printf '## Review Summary\n\n**Overall**: APPROVE')"
    assert_equal "$(jq -cS . "$SCRATCH/meta.json")" \
        '{"auth":"account","config":"absent","conversation_id":"conv-1","effort":"inherited","model":"default","model_confirmed":false,"reviewer":"agy","status":"SUCCESS","worktree_unchanged":true}'
    _assert_runner_left_worktree
}

@test "run: pre-existing uncommitted changes do not fail a review" {
    echo dirty >> "$WT/tracked.txt"
    echo new > "$WT/untracked.txt"
    _run
    assert_success
}

# --- Failed runs (exit 4) ------------------------------------------------------

@test "run: every unproven outcome is exit 4 and never prints a review" {
    local spec
    for spec in \
        '_result ERROR "**Overall**: APPROVE"' \
        '_result WAITING "**Overall**: APPROVE"' \
        '_result SUCCESS ""' \
        '_result SUCCESS "   \n\t  "' \
        '_result SUCCESS "Looks fine to me."' \
        ':' \
        '_result SUCCESS "**Overall**: APPROVE"; _result SUCCESS "**Overall**: APPROVE"' \
        '_result SUCCESS "**Overall**: APPROVE"; exit 1' \
        'echo "not json at all"; echo "{broken"'; do
        _behaviour "$spec"
        _run
        if [[ "$status" -ne 4 ]]; then
            echo "spec '$spec': expected exit 4, got $status" >&2
            return 1
        fi
        assert_output ""
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json" | grep -c 'SUCCESS')" 0
    done
    _assert_runner_left_worktree
}

@test "run: a response without a complete verdict line is exit 4" {
    local response
    for response in \
        'I could not review this branch. Expected output: Overall: APPROVE, REQUEST_CHANGES or COMMENT.' \
        'Overall: APPROVED' \
        'Overall: APPROVE or COMMENT' \
        '**Overall**: APPROVE / REQUEST_CHANGES / COMMENT' \
        'Overall: APPROVE REQUEST_CHANGES COMMENT' \
        'The Overall: APPROVE' \
        'Overall: approve'; do
        _behaviour "_result SUCCESS \"## Review Summary\\n\\n${response}\\n\""
        _run
        if [[ "$status" -ne 4 ]]; then
            echo "response '$response': expected exit 4, got $status" >&2
            return 1
        fi
        assert_output ""
        [[ "$stderr" == *"no complete verdict line"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "NO_RESULT"
    done
}

@test "run: a complete verdict line is accepted anywhere in the response" {
    local response
    for response in \
        '## Review Summary\n\n**Overall**: REQUEST_CHANGES\n\n## Major Issues\n- x' \
        'Overall: COMMENT' \
        '  **Overall: APPROVE**  \r\nmore text after the verdict' \
        '__Overall__ :  COMMENT\n\nThis was a static review.'; do
        _behaviour "_result SUCCESS \"${response}\""
        _run
        if [[ "$status" -ne 0 ]]; then
            echo "response '$response': expected exit 0, got $status: $stderr" >&2
            return 1
        fi
        assert_equal "$output" "$(printf '%b' "$response")"
    done
}

@test "run: a missing, repeated or wrong-mode init event is exit 4" {
    local init
    for init in \
        '' \
        '{"event":"init","conversation_id":"conv-1","init":{"cwd":"x"}}' \
        '{"event":"init","conversation_id":"conv-1","init":{"cwd":"x","permission_mode":"auto"}}' \
        $'{"event":"init","init":{"permission_mode":"request-review"}}\n{"event":"init","init":{"permission_mode":"request-review"}}'; do
        MOCK_INIT="$init" _run
        if [[ "$status" -ne 4 ]]; then
            echo "init '$init': expected exit 4, got $status" >&2
            return 1
        fi
        assert_output ""
        [[ "$stderr" == *"init"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "ERROR"
    done
    MOCK_INIT='' _run
    [[ "$stderr" == *"expected exactly one init event, got 0"* ]]
    MOCK_INIT='{"event":"init","init":{"permission_mode":"auto"}}' _run
    [[ "$stderr" == *"init permission_mode is 'auto', not request-review"* ]]
}

@test "run: a failed run reports the reason, the error field and agy stderr" {
    _behaviour 'echo "trace from agy" >&2' '_result ERROR ""'
    _run
    assert_equal "$status" 4
    assert_equal "$output" ""
    [[ "$stderr" == *"result status is 'ERROR'"* ]]
    [[ "$stderr" == *"error: boom"* ]]
    [[ "$stderr" == *"trace from agy"* ]]
}

@test "run: a hanging agy is stopped by --timeout and reported as exit 4" {
    _behaviour 'sleep 30'
    _run --timeout 1
    assert_equal "$status" 4
    assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "TIMEOUT"
}

# --- Worktree changes (exit 5) -------------------------------------------------

@test "run: any worktree change is exit 5 even when agy reports SUCCESS" {
    local spec ok='; _result SUCCESS "**Overall**: APPROVE"'
    for spec in \
        'echo x > "$PWD/new-untracked.txt"' \
        'echo two > "$PWD/tracked.txt"' \
        'echo three > "$PWD/tracked.txt"; git add tracked.txt' \
        'git commit -q --allow-empty -m sneaky' \
        'mkdir -p "$PWD/ignored/cache" && echo y > "$PWD/ignored/cache/f"'; do
        _behaviour "${spec}${ok}"
        _run
        if [[ "$status" -ne 5 ]]; then
            echo "spec '$spec': expected exit 5, got $status" >&2
            return 1
        fi
        assert_output ""
        [[ "$stderr" == *"worktree changed during the review run"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "WORKTREE_CHANGED"
        assert_equal "$(jq -r '.worktree_unchanged' "$SCRATCH/meta.json")" "false"
        # Nothing is reverted; reset for the next case.
        git -C "$WT" reset -q --hard HEAD
        git -C "$WT" clean -qfdx
        git -C "$WT" reset -q --hard "$(git -C "$WT" rev-list --max-parents=0 HEAD)"
    done
}

@test "run: changes the git fingerprint cannot see are exit 5 (metadata scan)" {
    local spec ok='; _result SUCCESS "**Overall**: APPROVE"'
    for spec in \
        'printf bbbb > "$PWD/ignored/cache/f"; touch -r "$SCRATCH/f.mtime" "$PWD/ignored/cache/f"' \
        'git config review.sneaky yes' \
        'rm "$PWD/ignored/cache/f"' \
        'chmod 600 "$PWD/ignored/cache/g"'; do
        mkdir -p "$WT/ignored/cache"
        printf aaaa > "$WT/ignored/cache/f"
        printf gggg > "$WT/ignored/cache/g"
        touch -r "$WT/ignored/cache/f" "$SCRATCH/f.mtime"
        _behaviour "${spec}${ok}"
        _run
        if [[ "$status" -ne 5 ]]; then
            echo "spec '$spec': expected exit 5, got $status" >&2
            return 1
        fi
        assert_output ""
        [[ "$stderr" == *"changed paths"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "WORKTREE_CHANGED"
        git -C "$WT" config --unset review.sneaky || true
        rm -rf "$WT/ignored"
    done
}

@test "run: a no-op run on a repo with ignored content is exit 0" {
    mkdir -p "$WT/ignored/cache"
    printf aaaa > "$WT/ignored/cache/f"
    echo dirty >> "$WT/tracked.txt"
    _run
    assert_success
    assert_equal "$(jq -r '.worktree_unchanged' "$SCRATCH/meta.json")" "true"
}

@test "run: a linked worktree is reviewed with its git directories scanned" {
    git -C "$WT" worktree add -q "$SCRATCH/linked" -b side
    WT="$SCRATCH/linked" _run
    assert_success
    assert_equal "$(cat "$SCRATCH/cwd")" "$SCRATCH/linked"
    # A write to the shared git dir, outside the linked worktree's path.
    _behaviour 'echo "*.x" >> "$(git rev-parse --git-common-dir)/info/exclude"' \
        '_result SUCCESS "**Overall**: APPROVE"'
    WT="$SCRATCH/linked" _run
    assert_equal "$status" 5
    [[ "$stderr" == *"$WT/.git/info/exclude"* ]]
    # The metadata file may not live in the shared git dir either.
    run bash "$RUNNER" --worktree "$SCRATCH/linked" --prompt-file "$SCRATCH/prompt.txt" \
        --meta-file "$WT/.git/meta.json"
    assert_equal "$status" 2
}

@test "run: the metadata file is replaced atomically and never through a symlink" {
    ln -s "$WT/tracked.txt" "$SCRATCH/meta-link.json"
    run --separate-stderr bash "$RUNNER" --worktree "$WT" --prompt-file "$SCRATCH/prompt.txt" \
        --meta-file "$SCRATCH/meta-link.json"
    assert_equal "$status" 2
    [[ "$stderr" == *"must not be a symlink"* ]]
    assert_equal "$(cat "$WT/tracked.txt")" "one"
    [[ ! -e "$SCRATCH/argv" ]]
    # An existing regular file is replaced; no temporary file is left behind.
    echo old > "$SCRATCH/meta.json"
    _run
    assert_success
    assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "SUCCESS"
    assert_equal "$(find "$SCRATCH" -maxdepth 1 -name '.review-agy-meta.*' | wc -l)" 0
}

# --- Review configuration (.tarnished/review-agy.json, #339) ----------------

SHIPPED_CONFIG="${SCRIPT_DIR}/templates/agy/.tarnished/review-agy.json"

# _config <content> [<worktree>]: commit <content> (printf %s) as the
# worktree's .tarnished/review-agy.json.
_config() {
    local wt="${2:-$WT}"
    mkdir -p "$wt/.tarnished"
    printf '%s' "$1" > "$wt/.tarnished/review-agy.json"
    git -C "$wt" add .tarnished/review-agy.json
    git -C "$wt" commit -q -m config
}

# _arg_after <flag>: the argv element after <flag>, and how often <flag> occurs.
_arg_after() {
    awk -v f="$1" 'p { print; p = 0 } $0 == f { p = 1 }' "$SCRATCH/argv"
}

_assert_no_forbidden_flags() {
    local forbidden
    for forbidden in -p --print --prompt --mode --dangerously-skip-permissions; do
        if grep -qxF -- "$forbidden" "$SCRATCH/argv"; then
            echo "forbidden flag $forbidden" >&2
            return 1
        fi
    done
}

@test "config: the shipped file passes --model and --effort and is confirmed by init.model" {
    _config "$(cat "$SHIPPED_CONFIG")"
    _run
    assert_success
    assert_output "$(printf '## Review Summary\n\n**Overall**: APPROVE')"
    assert_equal "$(grep -cxF -- --model "$SCRATCH/argv")" 1
    assert_equal "$(grep -cxF -- --effort "$SCRATCH/argv")" 1
    assert_equal "$(_arg_after --model)" "gemini-4-neon-high"
    assert_equal "$(_arg_after --effort)" "high"
    _assert_no_forbidden_flags
    assert_equal "$(jq -cS . "$SCRATCH/meta.json")" \
        '{"auth":"account","config":"valid","conversation_id":"conv-1","effort":"high","model":"gemini-4-neon-high","model_confirmed":true,"reviewer":"agy","status":"SUCCESS","worktree_unchanged":true}'
    # Reading the file is not a detected change, and nothing is left behind.
    _assert_runner_left_worktree
}

@test "config: unset values are not passed and are recorded as before" {
    mkdir -p "$HOME/.gemini/antigravity-cli"
    echo '{"model":"Saved Label"}' > "$HOME/.gemini/antigravity-cli/settings.json"
    local content
    for content in '{"model":"m-1"}' '{"effort":"low"}' '{"model":null,"effort":null}' '{}'; do
        _config "$content"
        _run
        assert_success
        local model effort
        model="$(jq -r '.model // empty' <<< "$content")"
        effort="$(jq -r '.effort // empty' <<< "$content")"
        assert_equal "$(_arg_after --model)" "$model"
        assert_equal "$(_arg_after --effort)" "$effort"
        assert_equal "$(jq -r '.model' "$SCRATCH/meta.json")" "${model:-Saved Label (configured)}"
        assert_equal "$(jq -r '.effort' "$SCRATCH/meta.json")" "${effort:-inherited}"
        assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "valid"
        assert_equal "$(jq -r '.model_confirmed' "$SCRATCH/meta.json")" "$([[ -n "$model" ]] &&
            echo true || echo false)"
    done
}

@test "config: invalid content is exit 4 before agy runs, without echoing the value" {
    local long content
    long="$(printf 'a%.0s' {1..129})"
    local -a cases=(
        '{"model":"-x"}'
        '{"model":"a b"}'
        '{"model":"a\n--mode"}'
        '{"model":"a\n"}'
        "{\"model\":\"${long}\"}"
        '{"model":1}'
        '{"model":["a"]}'
        '{"model":""}'
        '{"effort":"ultra"}'
        '{"effort":"HIGH"}'
        '{"effort":""}'
        '{"model":"a","extra":1}'
        '{"$comment":1}'
        '[{"model":"a"}]'
        '{"model":"a"}{"model":"b"}'
        '{"model":'
        ''
        '{"model":"x-low","effort":"high"}'
        "{\"model\":\"a\"$(printf ' %.0s' {1..4084})}"
    )
    for content in "${cases[@]}"; do
        rm -f "$SCRATCH/argv" "$SCRATCH/meta.json"
        _config "$content"
        _run
        if [[ "$status" -ne 4 ]]; then
            echo "config '${content:0:60}': expected exit 4, got $status" >&2
            return 1
        fi
        assert_output ""
        [[ ! -e "$SCRATCH/argv" ]]
        [[ "$stderr" == *"invalid review configuration $WT/.tarnished/review-agy.json"* ]]
        [[ "$stderr" != *"--mode"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "CONFIG_INVALID"
        assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "invalid"
        assert_equal "$(jq -r '.model_confirmed' "$SCRATCH/meta.json")" "false"
    done
    # The size limit is exactly 4096 bytes.
    _config "{\"model\":\"a\"$(printf ' %.0s' {1..4083})}"
    assert_equal "$(wc -c < "$WT/.tarnished/review-agy.json")" 4096
    _run
    assert_success
}

@test "config: a symlink, a symlinked .tarnished or a directory is exit 4" {
    cp "$SHIPPED_CONFIG" "$SCRATCH/outside.json"
    mkdir -p "$WT/.tarnished"
    ln -s "$SCRATCH/outside.json" "$WT/.tarnished/review-agy.json"
    _run
    assert_equal "$status" 4
    [[ ! -e "$SCRATCH/argv" ]]
    rm -rf "$WT/.tarnished"
    mkdir -p "$SCRATCH/outdir"
    cp "$SHIPPED_CONFIG" "$SCRATCH/outdir/review-agy.json"
    ln -s "$SCRATCH/outdir" "$WT/.tarnished"
    _run
    assert_equal "$status" 4
    [[ ! -e "$SCRATCH/argv" ]]
    rm "$WT/.tarnished"
    # A symlinked parent is invalid even when the file is not reachable
    # through it: a dangling link, or a link to a directory without the file.
    local target
    mkdir -p "$SCRATCH/emptydir"
    for target in "$SCRATCH/no-such-dir" "$SCRATCH/emptydir"; do
        rm -f "$SCRATCH/argv" "$SCRATCH/meta.json"
        ln -s "$target" "$WT/.tarnished"
        _run
        assert_equal "$status" 4
        [[ ! -e "$SCRATCH/argv" ]]
        [[ "$stderr" == *"symlinks are not allowed"* ]]
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "CONFIG_INVALID"
        assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "invalid"
        rm "$WT/.tarnished"
    done
    mkdir -p "$WT/.tarnished/review-agy.json"
    touch "$WT/.tarnished/review-agy.json/keep"
    _run
    assert_equal "$status" 4
    [[ ! -e "$SCRATCH/argv" ]]
    [[ "$stderr" == *"not a regular file"* ]]
    assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "CONFIG_INVALID"
}

@test "config: an unreadable file falls back to agy's settings with a warning" {
    [[ "$(id -u)" -ne 0 ]] || skip "root reads any file"
    _config "$(cat "$SHIPPED_CONFIG")"
    chmod 000 "$WT/.tarnished/review-agy.json"
    _run
    chmod 644 "$WT/.tarnished/review-agy.json"
    assert_success
    [[ "$stderr" == *"cannot read $WT/.tarnished/review-agy.json"* ]]
    ! grep -qxF -- --model "$SCRATCH/argv"
    ! grep -qxF -- --effort "$SCRATCH/argv"
    assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "unreadable"
    assert_equal "$(jq -r '.model' "$SCRATCH/meta.json")" "default"
    assert_equal "$(jq -r '.effort' "$SCRATCH/meta.json")" "inherited"
}

@test "config: a model agy rejects is exit 4 with the hint and agy's error" {
    _config '{"model":"no-such-model-xyz","effort":"high"}'
    _behaviour '_result ERROR ""' 'exit 1'
    MOCK_INIT='' _run
    assert_equal "$status" 4
    assert_output ""
    [[ "$stderr" == *"expected exactly one init event, got 0"* ]]
    [[ "$stderr" == *"(requested --model no-such-model-xyz --effort high from .tarnished/review-agy.json; check agy models)"* ]]
    [[ "$stderr" == *"error: boom"* ]]
    assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "ERROR"
    assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "valid"
    assert_equal "$(jq -r '.model_confirmed' "$SCRATCH/meta.json")" "false"
}

@test "config: an init.model that differs from the requested model is exit 4" {
    _config '{"model":"m-1"}'
    local init
    for init in \
        '{"event":"init","init":{"permission_mode":"request-review","model":"other"}}' \
        '{"event":"init","init":{"permission_mode":"request-review"}}' \
        '{"event":"init","init":{"permission_mode":"request-review","model":"m-1 "}}' \
        '{"event":"init","init":{"permission_mode":"request-review","model":"m-1\n"}}' \
        '{"event":"init","init":{"permission_mode":"request-review","model":"m-1\n\n"}}' \
        '{"event":"init","init":{"permission_mode":"request-review","model":"m-1\u0000"}}' \
        '{"event":"init","init":{"permission_mode":"request-review","model":"m\u0000-1"}}'; do
        MOCK_INIT="$init" _run
        assert_equal "$status" 4
        assert_output ""
        assert_equal "$(jq -r '.status' "$SCRATCH/meta.json")" "MODEL_MISMATCH"
        assert_equal "$(jq -r '.model_confirmed' "$SCRATCH/meta.json")" "false"
    done
    MOCK_INIT='{"event":"init","init":{"permission_mode":"request-review","model":"other"}}' _run
    [[ "$stderr" == *"init model is 'other', not the requested 'm-1'"* ]]
    MOCK_INIT='{"event":"init","init":{"permission_mode":"request-review"}}' _run
    [[ "$stderr" == *"init model is 'missing', not the requested 'm-1'"* ]]
    # Control characters are not echoed raw.
    MOCK_INIT='{"event":"init","init":{"permission_mode":"request-review","model":"m-1\n"}}' _run
    [[ "$stderr" == *"init model is 'm-1?', not the requested 'm-1'"* ]]
}

@test "config: read from --worktree, not from the current directory" {
    mkdir -p "$SCRATCH/cwd-repo"
    git init -q "$SCRATCH/cwd-repo"
    git -C "$SCRATCH/cwd-repo" config user.email t@example.com
    git -C "$SCRATCH/cwd-repo" config user.name t
    _config '{"model":"cwd-model"}' "$SCRATCH/cwd-repo"
    cd "$SCRATCH/cwd-repo"
    _run
    assert_success
    ! grep -qxF -- --model "$SCRATCH/argv"
    assert_equal "$(jq -r '.config' "$SCRATCH/meta.json")" "absent"
    _config "$(cat "$SHIPPED_CONFIG")"
    _run
    assert_success
    assert_equal "$(_arg_after --model)" "gemini-4-neon-high"
}

@test "config: a linked worktree uses its own checkout" {
    git -C "$WT" worktree add -q "$SCRATCH/linked" -b side
    _config '{"model":"branch-model","effort":"low"}' "$SCRATCH/linked"
    WT="$SCRATCH/linked" _run
    assert_success
    assert_equal "$(_arg_after --model)" "branch-model"
    assert_equal "$(_arg_after --effort)" "low"
    _run
    assert_success
    ! grep -qxF -- --model "$SCRATCH/argv"
}

@test "config: a configured run leaves ~/.gemini byte-identical" {
    mkdir -p "$HOME/.gemini/antigravity-cli"
    echo '{"model":"Saved Label","permissions":{"deny":["read_file(x)"]}}' \
        > "$HOME/.gemini/antigravity-cli/settings.json"
    find "$HOME/.gemini" -type f -exec sha256sum {} + | sort > "$SCRATCH/gemini.before"
    _config "$(cat "$SHIPPED_CONFIG")"
    _run
    assert_success
    find "$HOME/.gemini" -type f -exec sha256sum {} + | sort | cmp - "$SCRATCH/gemini.before"
    # The configured model replaces the saved label in the record.
    assert_equal "$(jq -r '.model' "$SCRATCH/meta.json")" "gemini-4-neon-high"
}

@test "config: the probe never reads the configuration" {
    _config '{"model":"-x"}'
    cd "$WT"
    run --separate-stderr bash "$RUNNER" --probe
    assert_success
    assert_output "auth=account"
}

# --- Usage (exit 2) ------------------------------------------------------------

@test "usage errors are exit 2" {
    run bash "$RUNNER" --bogus
    assert_equal "$status" 2
    run bash "$RUNNER" --worktree "$WT"
    assert_equal "$status" 2
    run bash "$RUNNER" --worktree "$SCRATCH/home" --prompt-file "$SCRATCH/prompt.txt"
    assert_equal "$status" 2
    run bash "$RUNNER" --worktree "$WT" --prompt-file "$SCRATCH/missing.txt"
    assert_equal "$status" 2
    run bash "$RUNNER" --worktree "$WT" --prompt-file "$SCRATCH/prompt.txt" --timeout 0
    assert_equal "$status" 2
    run bash "$RUNNER" --worktree "$WT" --prompt-file "$SCRATCH/prompt.txt" --meta-file "$WT/meta.json"
    assert_equal "$status" 2
    [[ ! -e "$SCRATCH/argv" ]]
    _assert_runner_left_worktree
}
