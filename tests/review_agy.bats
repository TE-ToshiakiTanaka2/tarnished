#!/usr/bin/env bats

# #336: the Antigravity CLI reviewer runner (.claude/scripts/review-agy.sh).
# A mock `agy` on PATH records its argv, stdin and --settings value, and
# emits scripted stream-json output; the reviewed worktree is a temporary
# git repository. No real agy is ever run.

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

# The mock: `agy models` per MOCK_MODELS (ok | signedout); any other call
# records argv/stdin/settings and then sources $SCRATCH/behaviour.
_mock_agy() {
    cat > "$1" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == models ]]; then
    echo models >> "$SCRATCH/models.log"
    case "${MOCK_MODELS:-ok}" in
        ok) echo "model-a"; echo "model-b" ;;
        signedout) echo "Error: Please sign in to view available models." >&2; exit 1 ;;
    esac
    exit 0
fi
printf '%s\n' "$@" > "$SCRATCH/argv"
pwd > "$SCRATCH/cwd"
prev=""
for a in "$@"; do
    [[ "$prev" == --settings ]] && printf '%s' "$a" > "$SCRATCH/settings.json"
    prev="$a"
done
cat > "$SCRATCH/stdin"
_result() {
    jq -nc --arg s "$1" --arg r "$(printf '%b' "$2")" \
        '{event:"result",result:{conversation_id:"conv-1",status:$s,response:$r,error:"boom"}}'
}
echo '{"event":"init","conversation_id":"conv-1","init":{"cwd":"x"}}'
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
        '{"auth":"account","conversation_id":"conv-1","effort":"default","model":"default","reviewer":"agy","status":"SUCCESS","worktree_unchanged":true}'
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
