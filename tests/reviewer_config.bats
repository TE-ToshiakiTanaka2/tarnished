#!/usr/bin/env bats

# #339: one declaration site per external reviewer (NFR-1, FR-1, FR-2, FR-9).
# Codex: .codex/config.toml (≡ template). Antigravity CLI:
# .tarnished/review-agy.json (≡ template). Design records (docs/design/),
# review records (docs/review/) and tests/ are frozen or test data and are
# excluded from the repository-wide id guards.

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

bats_require_minimum_version 1.5.0

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

# Tracked files outside the excluded trees that match the ERE "$1".
_tracked_matches() {
    git -C "$SCRIPT_DIR" grep -lE "$1" -- . \
        ':!docs/design' ':!docs/review' ':!tests' || true
}

@test "Codex config pins gpt-6.3-astra at high effort and matches the template" {
    run cmp "$SCRIPT_DIR/.codex/config.toml" "$SCRIPT_DIR/templates/codex/.codex/config.toml"
    assert_success
    run grep -Fx 'model = "gpt-6.3-astra"' "$SCRIPT_DIR/.codex/config.toml"
    assert_success
    run grep -Fx 'model_reasoning_effort = "high"' "$SCRIPT_DIR/.codex/config.toml"
    assert_success
}

@test "the previous Codex model id appears in no distributed file" {
    run _tracked_matches 'gpt-6-astra'
    assert_success
    assert_output ""
}

@test "a Gemini model id appears only in the two review-agy.json copies" {
    # Matches ids such as gemini-4-neon-high, not ~/.gemini, GEMINI_API_KEY
    # or the provider name "gemini".
    local file
    while IFS= read -r file; do
        [[ -n "$file" ]] || continue
        case "$file" in
            .tarnished/review-agy.json | templates/agy/.tarnished/review-agy.json) ;;
            *) fail "Gemini model id outside the agy review configuration: $file" ;;
        esac
    done < <(_tracked_matches 'gemini-[A-Za-z0-9]')
}

@test "a GPT model id appears only in the two .codex/config.toml copies" {
    local file
    while IFS= read -r file; do
        [[ -n "$file" ]] || continue
        case "$file" in
            .codex/config.toml | templates/codex/.codex/config.toml) ;;
            *) fail "GPT model id outside the Codex configuration: $file" ;;
        esac
    done < <(_tracked_matches 'gpt-[0-9]')
}

@test "the shipped review-agy.json passes the runner's validation and consistency rule" {
    # Validated by the runner itself against a mock agy, so the rules are not
    # restated here. The mock reports --model as init.model.
    local scratch wt
    scratch="$(mktemp -d)"
    wt="$scratch/wt"
    mkdir -p "$scratch/bin" "$scratch/home" "$wt/.tarnished"
    cat > "$scratch/bin/agy" <<'MOCK'
#!/bin/bash
if [[ "${1:-}" == models ]]; then echo model-a; exit 0; fi
prev="" model=""
for a in "$@"; do [[ "$prev" == --model ]] && model="$a"; prev="$a"; done
cat > /dev/null
jq -nc --arg m "$model" '{event: "init", init: {permission_mode: "request-review", model: $m}}'
jq -nc '{event: "result", result: {conversation_id: "c", status: "SUCCESS",
    response: "**Overall**: COMMENT"}}'
MOCK
    chmod +x "$scratch/bin/agy"
    git init -q "$wt"
    cp "$SCRIPT_DIR/templates/agy/.tarnished/review-agy.json" "$wt/.tarnished/review-agy.json"
    git -C "$wt" add -A
    git -C "$wt" -c user.email=t@example.com -c user.name=t commit -q -m init
    echo "Review." > "$scratch/prompt.txt"
    HOME="$scratch/home" TMPDIR="$scratch" PATH="$scratch/bin:$PATH" run bash \
        "$SCRIPT_DIR/templates/claude/.claude/scripts/review-agy.sh" --worktree "$wt" \
        --prompt-file "$scratch/prompt.txt" --meta-file "$scratch/meta.json"
    local meta=""
    [[ ! -f "$scratch/meta.json" ]] || meta="$(jq -c '{model, effort, config, model_confirmed, status}' \
        "$scratch/meta.json")"
    rm -rf "$scratch"
    assert_success
    assert_equal "$meta" \
        '{"model":"gemini-4-neon-high","effort":"high","config":"valid","model_confirmed":true,"status":"SUCCESS"}'
}
