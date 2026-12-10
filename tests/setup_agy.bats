#!/usr/bin/env bats

# Tests for the Antigravity CLI post.sh helper (#336):
#   templates/agy/.devcontainer/scripts/setup_agy.sh::setup_agy
# The helper runs in a clean environment under `set -e`, sourced the way
# post.sh sources it, with a private PATH, a temporary HOME, mocked sudo/agy
# executables that record any invocation, and a mocked installer delivered
# through AGY_INSTALLER_URL=file://...

load 'libs/bats-support/load'
load 'libs/bats-assert/load'

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
AGY_HELPER="${SCRIPT_DIR}/templates/agy/.devcontainer/scripts/setup_agy.sh"

setup() {
    SCRATCH="$(mktemp -d)"
    export SCRATCH
    BIN="$SCRATCH/bin"
    mkdir -p "$BIN" "$SCRATCH/home" "$SCRATCH/tmp" "$SCRATCH/mockbin"

    local tool
    for tool in bash dirname mkdir cat rm mktemp chmod touch curl timeout; do
        ln -s "$(command -v "$tool")" "$BIN/$tool"
    done

    # sudo must never be called.
    cat > "$BIN/sudo" <<'EOF'
#!/bin/bash
echo "$*" >> "$SCRATCH/sudo.log"
exit 1
EOF
    chmod +x "$BIN/sudo"

    # The agy binary the mock installer drops; it must never be executed.
    cat > "$SCRATCH/mockbin/agy" <<'EOF'
#!/bin/bash
echo "$*" >> "$SCRATCH/agy.log"
mkdir -p "$HOME/.gemini"
EOF
    chmod +x "$SCRATCH/mockbin/agy"

    # Mock installer: records its run, then behaves per INSTALLER_MODE.
    cat > "$SCRATCH/install.sh" <<'EOF'
#!/bin/bash
set -euo pipefail
echo "ran $*" >> "$SCRATCH/installer.log"
case "${INSTALLER_MODE:-ok}" in
    ok)
        mkdir -p "$HOME/.local/bin"
        cp "$SCRATCH/mockbin/agy" "$HOME/.local/bin/agy"
        chmod +x "$HOME/.local/bin/agy"
        ;;
    fail) echo "Fatal: simulated failure" >&2; exit 1 ;;
    nobin) exit 0 ;;
    hang) trap "" TERM; sleep 30 ;;
esac
EOF
    ln -s "$(command -v cp)" "$BIN/cp"
}

teardown() {
    chmod -R u+w "$SCRATCH" 2>/dev/null || true
    case "${SCRATCH:-}" in
        /tmp/*) rm -rf "$SCRATCH" ;;
    esac
}

# _run_setup_agy: source the helper like post.sh does and call setup_agy.
_run_setup_agy() {
    run env -i HOME="$SCRATCH/home" PATH="${TEST_PATH:-$BIN}" SCRATCH="$SCRATCH" \
        TMPDIR="$SCRATCH/tmp" INSTALLER_MODE="${INSTALLER_MODE:-ok}" \
        _SETUP_AGY_INSTALL_TIMEOUT="${_SETUP_AGY_INSTALL_TIMEOUT:-}" \
        _SETUP_AGY_INSTALL_KILL_AFTER="${_SETUP_AGY_INSTALL_KILL_AFTER:-}" \
        AGY_INSTALLER_URL="${AGY_INSTALLER_URL:-file://$SCRATCH/install.sh}" \
        bash -c 'set -e; source "$1"; setup_agy; echo "survived-set-e rc=$?"' _ "$AGY_HELPER"
}

# Invariants of every case: no sudo, agy never executed, no ~/.gemini state,
# no temp files left behind, and the helper returned 0 under set -e.
_assert_invariants() {
    assert_success
    assert_output --partial "survived-set-e rc=0"
    [[ ! -e "$SCRATCH/sudo.log" ]] || { echo "sudo ran" >&2; return 1; }
    [[ ! -e "$SCRATCH/agy.log" ]] || { echo "agy ran" >&2; return 1; }
    [[ ! -e "$SCRATCH/home/.gemini" ]] || { echo "~/.gemini created" >&2; return 1; }
    [[ -z "$(ls -A "$SCRATCH/tmp")" ]] || { echo "temp files left" >&2; return 1; }
}

_assert_hint() {
    assert_output --partial "  Install manually later: curl -fsSL https://antigravity.google/cli/install.sh | bash"
}

_assert_guidance() {
    assert_output --partial "To authenticate, run: agy"
    assert_output --partial "sign in with your Google account"
    assert_output --partial 'export GEMINI_API_KEY=<key> and set "modelProvider": "gemini"'
    assert_output --partial "Sign-in is not persisted across container rebuilds"
}

@test "setup_agy skips without downloading when ~/.local/bin/agy is executable" {
    mkdir -p "$SCRATCH/home/.local/bin"
    cp "$SCRATCH/mockbin/agy" "$SCRATCH/home/.local/bin/agy"
    _run_setup_agy
    _assert_invariants
    assert_output --partial "  - Antigravity CLI already installed: $SCRATCH/home/.local/bin/agy"
    _assert_guidance
    [[ ! -e "$SCRATCH/installer.log" ]]
}

@test "setup_agy skips when agy is already on PATH elsewhere" {
    cp "$SCRATCH/mockbin/agy" "$BIN/agy"
    _run_setup_agy
    _assert_invariants
    assert_output --partial "  - Antigravity CLI already installed: $BIN/agy"
    [[ ! -e "$SCRATCH/installer.log" ]]
}

@test "setup_agy installs with the official installer and prints the guidance" {
    _run_setup_agy
    _assert_invariants
    assert_output --partial "  - Antigravity CLI installed: $SCRATCH/home/.local/bin/agy"
    _assert_guidance
    # ~/.local/bin is not on the helper's PATH: the PATH note is printed.
    assert_output --partial "is not on PATH in this shell"
    # The installer ran exactly once, with no arguments.
    assert_equal "$(cat "$SCRATCH/installer.log")" "ran "
    [[ -x "$SCRATCH/home/.local/bin/agy" ]]
    refute_output --partial "[WARN]"
}

@test "setup_agy warns and returns 0 when the installer cannot be downloaded" {
    AGY_INSTALLER_URL="file://$SCRATCH/missing.sh" _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] Could not download the Antigravity CLI installer from file://$SCRATCH/missing.sh"
    _assert_hint
    [[ ! -e "$SCRATCH/installer.log" ]]
}

@test "setup_agy warns and returns 0 when the installer fails" {
    INSTALLER_MODE=fail _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] The Antigravity CLI installer failed (exit 1)"
    _assert_hint
}

@test "setup_agy warns and returns 0 when the installer times out" {
    # A timeout mock that reports 124 as coreutils does on expiry, and
    # records the arguments it was given.
    rm "$BIN/timeout"
    cat > "$BIN/timeout" <<'EOF'
#!/bin/bash
echo "$*" >> "$SCRATCH/timeout.log"
exit 124
EOF
    chmod +x "$BIN/timeout"
    _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] The Antigravity CLI installer did not finish within 600s and was stopped (exit 124)"
    _assert_hint
    [[ "$(cat "$SCRATCH/timeout.log")" == "--kill-after=30 600 bash "* ]]
}

@test "setup_agy kills a TERM-ignoring installer at the deadline and returns 0" {
    ln -s "$(command -v sleep)" "$BIN/sleep"
    local start="$SECONDS"
    INSTALLER_MODE=hang _SETUP_AGY_INSTALL_TIMEOUT=1 _SETUP_AGY_INSTALL_KILL_AFTER=1 _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] The Antigravity CLI installer did not finish within 1s and was stopped (exit 137)"
    _assert_hint
    [[ $((SECONDS - start)) -lt 10 ]]
}

@test "setup_agy warns when the installer succeeds but leaves no binary" {
    INSTALLER_MODE=nobin _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] agy was not found at $SCRATCH/home/.local/bin/agy after installation"
    _assert_hint
}

@test "setup_agy warns and returns 0 without curl or wget" {
    rm "$BIN/curl"
    _run_setup_agy
    _assert_invariants
    assert_output --partial "  [WARN] Neither curl nor wget found. Skipping Antigravity CLI installation."
    _assert_hint
    [[ ! -e "$SCRATCH/installer.log" ]]
}

@test "setup_agy honours a post.sh-style block with set -e and continues" {
    # The block plugin_post_copy appends, followed by a sentinel line.
    mkdir -p "$SCRATCH/scripts"
    cp "$AGY_HELPER" "$SCRATCH/scripts/setup_agy.sh"
    cat > "$SCRATCH/scripts/post.sh" <<'EOF'
#!/bin/bash
set -e
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/setup_agy.sh" ]]; then
    source "${SCRIPT_DIR}/setup_agy.sh"
    setup_agy
fi
echo "post.sh continued"
EOF
    run env -i HOME="$SCRATCH/home" PATH="$BIN" SCRATCH="$SCRATCH" TMPDIR="$SCRATCH/tmp" \
        INSTALLER_MODE=fail AGY_INSTALLER_URL="file://$SCRATCH/install.sh" \
        bash "$SCRATCH/scripts/post.sh"
    assert_success
    assert_output --partial "[WARN] The Antigravity CLI installer failed (exit 1)"
    assert_output --partial "post.sh continued"
}
