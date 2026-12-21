#!/bin/bash
# =============================================================================
# Common Library for Devcontainer Setup
# =============================================================================
# This library provides shared utility functions used by setup.sh and all
# template plugins.
#
# Usage:
#   source "${SCRIPT_DIR}/scripts/lib/common.sh"
#
# =============================================================================

# Guard against multiple sourcing
[[ -n "${_COMMON_SH_LOADED:-}" ]] && return
_COMMON_SH_LOADED=1

# =============================================================================
# Color Constants
# =============================================================================

export COLOR_RED='\033[0;31m'
export COLOR_GREEN='\033[0;32m'
export COLOR_YELLOW='\033[1;33m'
export COLOR_BLUE='\033[0;34m'
export COLOR_CYAN='\033[0;36m'
export COLOR_BOLD='\033[1m'
export COLOR_NC='\033[0m' # No Color

# =============================================================================
# Output Helper Functions
# =============================================================================

print_header() {
    echo -e "${COLOR_BLUE}"
    echo "============================================================="
    echo "         Devcontainer Boilerplate Setup Script               "
    echo "============================================================="
    echo -e "${COLOR_NC}"
}

print_success() {
    echo -e "${COLOR_GREEN}[OK]${COLOR_NC} $1"
}

print_warning() {
    echo -e "${COLOR_YELLOW}[WARN]${COLOR_NC} $1"
}

print_error() {
    echo -e "${COLOR_RED}[ERROR]${COLOR_NC} $1" >&2
}

print_info() {
    echo -e "${COLOR_BLUE}[INFO]${COLOR_NC} $1"
}

print_section() {
    echo ""
    echo -e "${COLOR_BOLD}${COLOR_CYAN}=== $1 ===${COLOR_NC}"
    echo ""
}

# =============================================================================
# Agent Definition (#335)
# =============================================================================

# The known AI agents and the selection resolver live in a leaf library so
# that setup.sh, manifest.sh and the helpers below share one definition.
# shellcheck source=scripts/lib/agents.sh
source "$(dirname "${BASH_SOURCE[0]}")/agents.sh"

# =============================================================================
# Hashing
# =============================================================================

# Cross-platform sha256 wrapper. Picks sha256sum (Linux/devcontainer default)
# or shasum -a 256 (BSD/macOS default), extracts the leading 64-hex digest,
# and emits "sha256:<lowercase-hex>" on stdout. The "sha256:" prefix
# reserves space for future algorithm migrations (e.g., "blake3:") without
# rewriting old manifests (#265).
#
# Usage: sha256_file <path>
# Returns: 0 on success ("sha256:<hex>" on stdout); 1 on missing tool, missing
#          file, or malformed digest.
sha256_file() {
    local path="$1"

    if [[ ! -f "$path" ]]; then
        print_error "sha256_file: file not found: $path"
        return 1
    fi

    local hex
    if command -v sha256sum &> /dev/null; then
        hex=$(sha256sum < "$path") || return 1
        hex="${hex%% *}"
    elif command -v shasum &> /dev/null; then
        hex=$(shasum -a 256 < "$path") || return 1
        hex="${hex%% *}"
    else
        print_error "sha256_file: neither sha256sum nor shasum is available"
        return 1
    fi

    if [[ ${#hex} -ne 64 ]] || [[ ! "$hex" =~ ^[0-9a-f]+$ ]]; then
        print_error "sha256_file: malformed digest for $path"
        return 1
    fi

    printf 'sha256:%s' "$hex"
}

# =============================================================================
# Manifest Recording (#265)
# =============================================================================
#
# Manifest recording lets `setup.sh --upgrade` discover which files plugins
# would emit by intercepting copy_with_confirm and storing each successful
# copy in a global associative array. Recording is OFF by default; pre-#265
# callers see byte-equivalent behavior (NFR-1).

# Recording state. Defaults to off so a plain `setup.sh` run records nothing.
MANIFEST_RECORDING="${MANIFEST_RECORDING:-false}"
# Absolute path used to compute the relative key inside MANIFEST_TRACKED.
MANIFEST_RECORDING_ROOT="${MANIFEST_RECORDING_ROOT:-}"
MANIFEST_RECORDING_INPUT_ROOT="${MANIFEST_RECORDING_INPUT_ROOT:-}"
# Map: <repo-relative-path> → "sha256:<hex>". Declared lazily by
# manifest_recording_start to avoid `declare -gA` errors on older bash.
declare -gA MANIFEST_TRACKED 2>/dev/null || true
# Deletion intent is separate from installed-content ownership.
declare -gA MANIFEST_DELETED 2>/dev/null || true

# Globs (relative to MANIFEST_RECORDING_ROOT) that must NOT be tracked. Per
# FR-3 of #265: merge files, dynamic files, and user-owned files are excluded
# even though they may flow through copy_with_confirm during scaffolding.
# Defined here (in addition to manifest.sh) so that copy_with_confirm can
# consult it without sourcing manifest.sh first; manifest.sh re-exports the
# same list for its own use.
if ! declare -p MANIFEST_EXCLUDE_GLOBS &>/dev/null; then
    MANIFEST_EXCLUDE_GLOBS=(
        ".gitignore"
        ".tarnished-manifest.json"
        "modules.json"
        "docker-compose.yml"
        "CLAUDE.md"
        "AGENTS.md"
        "README.md"
        ".claude/settings.json"
        ".claude/settings.local.json"
        ".devcontainer/devcontainer.json"
        ".codex/config.local.toml"
        # Always-latest paths managed by refresh-assets.sh (#279). These
        # are mirrored on every container start from upstream tarnished;
        # they MUST NOT participate in manifest-driven --upgrade tracking
        # (the runtime whitelist lives in <project>/.tarnished/refresh.json).
        # Directory-managed paths list both the directory entry and the
        # dir/* form because _manifest_path_excluded uses bash glob match.
        # File-managed paths are listed exactly.
        ".claude/commands"
        ".claude/commands/*"
        ".claude/skills"
        ".claude/skills/*"
        ".claude/scripts"
        ".claude/scripts/*"
        ".claude/agents"
        ".claude/agents/*"
        ".claude/rules/shell.md"
        # The Codex-readable erd projection is refresh-managed from the same
        # source the scaffold generates it from (templates/claude/.claude/
        # commands/erd), closing the drift between .claude/commands/erd and
        # .tarnished/workflows/erd in downstream projects (#304).
        ".tarnished/workflows/erd"
        ".tarnished/workflows/erd/*"
        ".agents/skills"
        ".agents/skills/*"
        ".agents/skills.local"
        ".agents/skills.local/*"
        # Agent-owned refresh destinations appended in updater code from the
        # agent definition (not default refresh.json rows; #336).
        ".agents/mcp_config.json"
        ".tarnished/review-agy.json"
        ".tarnished/workflows/issue.md"
        ".tarnished/workflows/flow.md"
        ".tarnished/workflows/implement.md"
        ".tarnished/workflows/pr.md"
        ".tarnished/workflows/review.md"
        ".tarnished/workflows/README.md"
        ".tarnished/workflows/design.md"
        ".tarnished/workflows"
        ".tarnished/workflows/*"
        ".tarnished/workflows.local/issue.md"
        ".tarnished/workflows.local/flow.md"
        ".tarnished/workflows.local/implement.md"
        ".tarnished/workflows.local/pr.md"
        ".tarnished/workflows.local/review.md"
        ".tarnished/workflows.local/README.md"
        ".tarnished/workflows.local/design.md"
        ".tarnished/workflows.local"
        ".tarnished/workflows.local/*"
        ".tarnished/refresh.json"
        ".tarnished/backups"
        ".tarnished/backups/*"
        ".tarnished/refresh-state.json"
        ".tarnished/agent-profile.json"
        ".codex/config.toml"
        # User-owned overlay sidecars (#279 FR-4). Files in these
        # directories survive every refresh and MUST never be tracked
        # by the manifest either.
        ".claude/commands.local"
        ".claude/commands.local/*"
        ".claude/skills.local"
        ".claude/skills.local/*"
        ".claude/scripts.local"
        ".claude/scripts.local/*"
        ".claude/agents.local"
        ".claude/agents.local/*"
        ".claude/rules.local/shell.md"
        ".claude/rules.local"
        ".claude/rules.local/*"
        ".tarnished/workflows/erd.local"
        ".tarnished/workflows/erd.local/*"
        # CI workflow / GitHub-side configuration is routinely customized per
        # project (project numbers, owners, runner labels, additional jobs).
        # Treat .github/ as user-owned: scaffold still emits the templates
        # (copy_with_confirm performs the actual copy regardless of this
        # list — only recording is skipped), but --upgrade never records,
        # decides, or prunes these paths. Bash glob `*` inside `[[ == ]]`
        # spans `/`, so the single `.github/*` entry covers arbitrary depth
        # (e.g. .github/workflows/auto-tag.yml). (#286)
        ".github"
        ".github/*"
    )
fi

# Begin recording into MANIFEST_TRACKED. Clears prior state. The given root
# becomes the base for relative-path keys.
# Usage: manifest_recording_start <root_dir>
manifest_recording_start() {
    local root="$1"
    if [[ -z "$root" ]]; then
        print_error "manifest_recording_start: root_dir required"
        return 1
    fi
    MANIFEST_RECORDING_INPUT_ROOT="$(_abs_path "${root%/}")"
    MANIFEST_RECORDING_ROOT=$(manifest_physical_root "$MANIFEST_RECORDING_INPUT_ROOT") || return 1
    [[ -d "$MANIFEST_RECORDING_ROOT" ]] || return 1
    manifest_safe_path "$MANIFEST_RECORDING_ROOT" .tarnished-manifest.json || return 1
    MANIFEST_RECORDING=true
    # Clear prior state.
    unset MANIFEST_TRACKED MANIFEST_DELETED
    declare -gA MANIFEST_TRACKED MANIFEST_DELETED
}

# Stop recording. Does not clear MANIFEST_TRACKED; the snapshot remains
# readable until the next manifest_recording_start.
manifest_recording_stop() {
    MANIFEST_RECORDING=false
}

# Internal: test whether a relative path matches MANIFEST_EXCLUDE_GLOBS.
# Usage: _manifest_path_excluded <rel_path>
# Returns: 0 if excluded, 1 otherwise.
_manifest_path_excluded() {
    local rel="$1"
    local pat
    for pat in "${MANIFEST_EXCLUDE_GLOBS[@]}"; do
        # shellcheck disable=SC2053
        [[ "$rel" == $pat ]] && return 0
    done
    return 1
}

# Relative inventory keys cannot escape a scope or break line-based serialization.
_manifest_relative_path_valid() {
    local rel="$1" part
    [[ -n "$rel" && "$rel" != /* && "$rel" != */ ]] || return 1
    [[ ! "$rel" =~ [[:cntrl:]] ]] || return 1
    local parts=()
    IFS='/' read -r -a parts <<< "$rel"
    for part in "${parts[@]}"; do
        [[ -n "$part" && "$part" != . && "$part" != .. ]] || return 1
    done
}

# Maintenance is a positive policy, not everything outside an exclusion list.
# Prefixes support module scopes; staging determines which helpers were delivered.
_manifest_path_eligible() {
    local rel="$1" scoped
    _manifest_relative_path_valid "$rel" || return 1
    [[ ! "$rel" =~ (^|/)[^/]*\.local(/|$) ]] || return 1
    case "$rel" in
        .devcontainer/scripts/*.sh) scoped="$rel" ;;
        */.devcontainer/scripts/*.sh) scoped=".devcontainer/${rel#*/.devcontainer/}" ;;
        *) return 1 ;;
    esac
    [[ "${scoped##*/}" != post.sh ]] || return 1
    ! _manifest_path_excluded "$rel" && ! _manifest_path_excluded "$scoped"
}

# Establish the physical maintenance boundary. Host filesystem aliases above
# this root are allowed (for example macOS /var); the selected root leaf cannot
# itself be a symlink. Missing private descendants use their existing parent's
# physical spelling without requiring GNU realpath options.
manifest_physical_root() {
    local root="$1" ancestor suffix="" physical
    while [[ "$root" != / && "$root" == */ ]]; do root="${root%/}"; done
    [[ "$root" == /* && "$root" != / ]] || return 1
    _manifest_relative_path_valid "${root#/}" || return 1
    [[ ! -L "$root" ]] || return 1
    ancestor="$root"
    while [[ ! -e "$ancestor" && ! -L "$ancestor" ]]; do
        suffix="/${ancestor##*/}$suffix"
        ancestor="${ancestor%/*}"
        [[ -n "$ancestor" ]] || ancestor=/
    done
    [[ -d "$ancestor" ]] || return 1
    physical=$(cd -P "$ancestor" && pwd -P) || return 1
    printf '%s%s' "${physical%/}" "$suffix"
}

# Only project-relative components are controlled update paths: reject every
# symlink and incompatible type below the canonical root, including the leaf.
manifest_safe_path() {
    local root="$1" rel="$2" kind="${3:-file}" path part
    _manifest_relative_path_valid "$rel" || return 1
    root=$(manifest_physical_root "$root") || return 1
    path="$root"
    local parts=()
    IFS='/' read -r -a parts <<< "$rel"
    local i
    for ((i = 0; i < ${#parts[@]}; i++)); do
        part="${parts[$i]}"
        path="$path/$part"
        [[ ! -L "$path" ]] || return 1
        if [[ -e "$path" ]]; then
            if [[ "$i" -lt $((${#parts[@]} - 1)) ]]; then
                [[ -d "$path" ]] || return 1
            elif [[ "$kind" == directory ]]; then
                [[ -d "$path" ]] || return 1
            else
                [[ -f "$path" ]] || return 1
            fi
        fi
    done
}

# Resolve only the recorded root prefix, never internal symlink components.
_manifest_recording_destination() {
    local dest="$1" abs rel
    abs=$(_abs_path "$dest")
    case "$abs" in
        "$MANIFEST_RECORDING_ROOT") printf '%s' "$MANIFEST_RECORDING_ROOT"; return 0 ;;
        "$MANIFEST_RECORDING_INPUT_ROOT") printf '%s' "$MANIFEST_RECORDING_ROOT"; return 0 ;;
        "$MANIFEST_RECORDING_ROOT"/*) rel="${abs#"$MANIFEST_RECORDING_ROOT/"}" ;;
        "$MANIFEST_RECORDING_INPUT_ROOT"/*) rel="${abs#"$MANIFEST_RECORDING_INPUT_ROOT/"}" ;;
        *) return 1 ;;
    esac
    _manifest_relative_path_valid "$rel" || return 1
    printf '%s/%s' "$MANIFEST_RECORDING_ROOT" "$rel"
}

# Rehash only the finite set successfully copied, after plugin transformations.
manifest_recording_rehash() {
    local rel hash
    local -A refreshed=()
    for rel in "${!MANIFEST_TRACKED[@]}"; do
        if ! _manifest_path_eligible "$rel" ||
            ! manifest_safe_path "$MANIFEST_RECORDING_ROOT" "$rel" ||
            ! hash=$(sha256_file "$MANIFEST_RECORDING_ROOT/$rel"); then
            print_error "Cannot establish installed baseline: $MANIFEST_RECORDING_ROOT/$rel"
            return 1
        fi
        refreshed["$rel"]="$hash"
    done
    for rel in "${!refreshed[@]}"; do
        MANIFEST_TRACKED["$rel"]="${refreshed[$rel]}"
    done
}

# Public: register an already-written file for manifest tracking. Plugins
# that emit files via `sed`, `awk`, `cat`, or other redirects that bypass
# copy_with_confirm should call this with the absolute (or relative)
# destination path *after* the file is written. When MANIFEST_RECORDING
# is off, this is a no-op, so it is safe to call unconditionally.
# Usage: manifest_track_file <dest>
manifest_track_file() {
    _record_tracked_copy "$(_abs_path "$1")"
}

# Internal: record one tracked copy. Called by copy_with_confirm after a
# successful cp when MANIFEST_RECORDING=true.
# Usage: _record_tracked_copy <abs_dest>
_record_tracked_copy() {
    local abs_dest="$1"
    [[ "$MANIFEST_RECORDING" != true ]] && return 0
    [[ -z "$MANIFEST_RECORDING_ROOT" ]] && return 0

    abs_dest=$(_manifest_recording_destination "$abs_dest") || return 0
    # Skip destinations outside the recording root (defensive — plugins
    # could write to /tmp for unrelated reasons).
    case "$abs_dest" in
        "$MANIFEST_RECORDING_ROOT"/*) ;;
        *) return 0 ;;
    esac

    local rel="${abs_dest#${MANIFEST_RECORDING_ROOT}/}"

    if ! _manifest_path_eligible "$rel" ||
        ! manifest_safe_path "$MANIFEST_RECORDING_ROOT" "$rel"; then
        return 0
    fi

    local hash
    if ! hash=$(sha256_file "$abs_dest"); then
        print_error "Cannot hash copied helper: $abs_dest"
        return 1
    fi
    MANIFEST_TRACKED["$rel"]="$hash"
}

# =============================================================================
# File Copy Utility Functions
# =============================================================================

# Global variables for file copy behavior (can be overridden by setup.sh)
OVERWRITE_ALL="${OVERWRITE_ALL:-false}"
skip_confirm="${skip_confirm:-false}"

# Validate scaffold destinations before any write/mkdir while recording is active.
_recording_destination_safe() {
    local dest="$1" kind="${2:-file}" abs rel
    [[ "$MANIFEST_RECORDING" == true ]] || return 0
    abs=$(_manifest_recording_destination "$dest") || return 1
    if [[ "$abs" == "$MANIFEST_RECORDING_ROOT" && "$kind" == directory ]]; then
        manifest_safe_path "$(dirname "$abs")" "${abs##*/}" directory
        return
    fi
    [[ "$abs" == "$MANIFEST_RECORDING_ROOT/"* ]] || return 1
    rel="${abs#"$MANIFEST_RECORDING_ROOT/"}"
    manifest_safe_path "$MANIFEST_RECORDING_ROOT" "$rel" "$kind"
}

# Copy a single file with overwrite confirmation
# Usage: copy_with_confirm <source> <destination>
copy_with_confirm() {
    local src="$1"
    local dest="$2"

    if ! _recording_destination_safe "$dest"; then
        print_warning "Skipped unsafe copy destination: $dest"
        return 1
    fi
    if [[ "$MANIFEST_RECORDING" == true ]]; then
        dest=$(_manifest_recording_destination "$dest") || return 1
    fi
    if [[ ! -f "$src" || -L "$src" ]]; then
        print_warning "Skipped non-regular copy source: $src"
        return 1
    fi

    # If destination doesn't exist, copy directly
    if [[ ! -e "$dest" ]]; then
        cp "$src" "$dest" || return 1
        _record_tracked_copy "$(_abs_path "$dest")" || return 1
        return 0
    fi

    # Handle existing file based on flags
    if [[ "$OVERWRITE_ALL" == true ]]; then
        cp "$src" "$dest" || return 1
        _record_tracked_copy "$(_abs_path "$dest")" || return 1
        return 0
    fi

    if [[ "$skip_confirm" == true ]]; then
        print_warning "Skipped: $dest (already exists)"
        return 0
    fi

    # Check if TTY is available for interactive confirmation
    if [[ ! -e /dev/tty ]] || ! : < /dev/tty 2>/dev/null; then
        # Non-interactive environment: skip by default
        print_warning "Skipped: $dest (already exists, non-interactive)"
        return 0
    fi

    # Interactive confirmation
    echo -n "File exists: $dest - Overwrite? [y/N]: "
    local response
    IFS='' read -r response < /dev/tty
    if [[ "$response" =~ ^[Yy] ]]; then
        cp "$src" "$dest" || return 1
        _record_tracked_copy "$(_abs_path "$dest")" || return 1
    else
        print_warning "Skipped: $dest (already exists)"
    fi
    return 0
}

# Internal: resolve a (possibly relative) path to absolute. Used by the
# manifest-recording hook so it can compute paths relative to
# MANIFEST_RECORDING_ROOT regardless of how the caller spelled the
# destination.
_abs_path() {
    local p="$1"
    if [[ "$p" = /* ]]; then
        printf '%s' "$p"
    else
        printf '%s/%s' "$(pwd)" "$p"
    fi
}

# Copy a directory recursively with overwrite confirmation for each file
# Usage: copy_dir_with_confirm <source_dir> <destination_dir>
copy_dir_with_confirm() {
    local src="$1"
    local dest="$2" inventory

    if ! _recording_destination_safe "$dest" directory; then
        print_warning "Skipped unsafe copy directory: $dest"
        return 1
    fi
    if [[ "$MANIFEST_RECORDING" == true ]]; then
        dest=$(_manifest_recording_destination "$dest") || return 1
    fi
    # Capture the complete source set before creating any target directories.
    inventory=$(mktemp) || return 1
    if ! find "$src" -type f -print0 > "$inventory"; then
        rm -f "$inventory"
        print_error "Cannot enumerate copy source: $src"
        return 1
    fi
    if ! mkdir -p "$dest"; then
        rm -f "$inventory"
        return 1
    fi

    while IFS= read -r -d '' file; do
        local rel_path="${file#$src/}"
        local dest_file="$dest/$rel_path"
        local dest_dir
        dest_dir="$(dirname "$dest_file")"

        if ! _recording_destination_safe "$dest_file"; then
            print_warning "Skipped unsafe copy destination: $dest_file"
            rm -f "$inventory"
            return 1
        fi
        if ! mkdir -p "$dest_dir" || ! copy_with_confirm "$file" "$dest_file"; then
            rm -f "$inventory"
            return 1
        fi
    done < "$inventory"
    rm -f "$inventory"
}

# =============================================================================
# JSON Utility Functions
# =============================================================================

# Strip JavaScript-style comments from JSONC while preserving comment markers
# inside string literals. Supports // line comments and /* block comments */.
# Usage: _strip_json_comments <input_file>
_strip_json_comments() {
    local input_file="$1"

    awk '
        BEGIN {
            in_string = 0
            escaped = 0
            in_block_comment = 0
        }
        {
            i = 1
            while (i <= length($0)) {
                c = substr($0, i, 1)
                n = (i < length($0)) ? substr($0, i + 1, 1) : ""

                if (in_block_comment) {
                    if (c == "*" && n == "/") {
                        in_block_comment = 0
                        i += 2
                    } else {
                        i++
                    }
                    continue
                }

                if (in_string) {
                    printf "%s", c
                    if (escaped) {
                        escaped = 0
                    } else if (c == "\\") {
                        escaped = 1
                    } else if (c == "\"") {
                        in_string = 0
                    }
                    i++
                    continue
                }

                if (c == "\"") {
                    in_string = 1
                    printf "%s", c
                    i++
                    continue
                }

                if (c == "/" && n == "/") {
                    break
                }

                if (c == "/" && n == "*") {
                    printf " "
                    in_block_comment = 1
                    i += 2
                    continue
                }

                printf "%s", c
                i++
            }
            print ""
        }
        END {
            if (in_block_comment) {
                exit 2
            }
        }
    ' "$input_file"
}

# Convert devcontainer JSONC to strict JSON and validate the result.
# Usage: _jsonc_to_json_file <input_file> <output_file>
_jsonc_to_json_file() {
    local input_file="$1"
    local output_file="$2"

    if ! _strip_json_comments "$input_file" > "$output_file"; then
        print_error "Invalid devcontainer JSON comments: $input_file"
        rm -f "$output_file"
        return 1
    fi

    if ! jq empty "$output_file"; then
        print_error "Invalid devcontainer JSON after removing comments: $input_file"
        rm -f "$output_file"
        return 1
    fi
}

# Merge two JSON files with deep merge strategy
# Usage: merge_json_files <base_file> <overlay_file> <output_file>
merge_json_files() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        print_error "Overlay file not found: $overlay_file"
        return 1
    fi

    # Deep merge using jq
    if ! jq -s '.[0] * .[1]' "$base_file" "$overlay_file" > "$output_file"; then
        print_error "Failed to merge JSON files"
        return 1
    fi
}

# Merge devcontainer.json files with special handling for customizations
# (extensions, settings, Zed). Generated projects carry no `features` key (#325);
# if a base or overlay does declare one it is deep-merged like any other
# top-level key, so a developer's own features survive add-module runs.
# Usage: merge_devcontainer_json <base_file> <overlay_file> <output_file>
merge_devcontainer_json() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        print_error "Overlay file not found: $overlay_file"
        return 1
    fi

    local base_json
    local overlay_json
    if ! base_json="$(mktemp)"; then
        print_error "Failed to create temporary file for devcontainer JSON merge"
        rm -f "$output_file"
        return 1
    fi
    if ! overlay_json="$(mktemp)"; then
        print_error "Failed to create temporary file for devcontainer JSON merge"
        rm -f "$base_json" "$output_file"
        return 1
    fi

    if ! _jsonc_to_json_file "$base_file" "$base_json"; then
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    if ! _jsonc_to_json_file "$overlay_file" "$overlay_json"; then
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    # Merge preserving all base fields and merging customizations. First deep
    # merge all other fields, then selectively merge extensions and settings.
    # customizations.zed is carried through but
    # emitted only when the base or the overlay declares it, so a run with no
    # Zed input anywhere produces byte-identical output to before #323.
    if ! jq -s '
        .[0] as $base | .[1] as $overlay |
        ($base.customizations.zed // null) as $base_zed |
        ($overlay.customizations.zed // null) as $overlay_zed |
        ($base | del(.customizations)) *
        ($overlay | del(.customizations)) *
        {
            customizations: (
                {
                    vscode: {
                        extensions: (($base.customizations.vscode.extensions // []) + ($overlay.customizations.vscode.extensions // []) | unique),
                        settings: (($base.customizations.vscode.settings // {}) * ($overlay.customizations.vscode.settings // {}))
                    }
                }
                + (if $base_zed == null and $overlay_zed == null then
                    {}
                  else
                    {
                        zed: (($base_zed // {}) * ($overlay_zed // {})
                              | .extensions = (
                                    (($base_zed // {}).extensions // [])
                                    + (($overlay_zed // {}).extensions // [])
                                    | unique
                                ))
                    }
                  end)
            )
        }
    ' "$base_json" "$overlay_json" > "$output_file"; then
        print_error "Failed to merge devcontainer JSON files"
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    rm -f "$base_json" "$overlay_json"
}

# Merge Claude settings.json files with special handling for permissions and hooks
# Usage: merge_claude_settings <base_file> <overlay_file> <output_file>
merge_claude_settings() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        # If overlay doesn't exist, just use base
        cp "$base_file" "$output_file"
        return 0
    fi

    # Deep-merge every top-level key, then override permissions and hooks with
    # array unions. Rebuilding the object from only those two keys would discard
    # everything else settings.json can carry -- `model`, `env`, `statusLine`,
    # and any user-authored key -- on every re-run and every `setup.sh --upgrade`,
    # since this function is called whenever a target settings.json already exists.
    # Hook events other than PreToolUse/PostToolUse survive through the same deep
    # merge rather than being dropped by an exhaustive rebuild.
    if ! jq -s '
        .[0] as $base | .[1] as $overlay |
        ($base * $overlay)
        | .permissions = (
            (($base.permissions // {}) * ($overlay.permissions // {}))
            | .allow = ((($base.permissions.allow // []) + ($overlay.permissions.allow // [])) | unique)
            | .deny  = ((($base.permissions.deny  // []) + ($overlay.permissions.deny  // [])) | unique)
          )
        | .hooks = (
            (($base.hooks // {}) * ($overlay.hooks // {}))
            | .PreToolUse  = ((($base.hooks.PreToolUse  // []) + ($overlay.hooks.PreToolUse  // [])) | unique)
            | .PostToolUse = ((($base.hooks.PostToolUse // []) + ($overlay.hooks.PostToolUse // [])) | unique)
          )
    ' "$base_file" "$overlay_file" > "$output_file"; then
        print_error "Failed to merge Claude settings files"
        return 1
    fi
}

# Merge Claude settings.json with hook array concatenation
# Usage: merge_claude_settings_hooks <base_file> <overlay_file> <output_file>
merge_claude_settings_hooks() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        return 0
    fi

    # Merge settings with hook array concatenation
    if ! jq -s '
        .[0] as $base | .[1] as $lang |
        $base * {
            hooks: {
                PreToolUse: (($base.hooks.PreToolUse // []) + ($lang.hooks.PreToolUse // []) | unique),
                PostToolUse: (($base.hooks.PostToolUse // []) + ($lang.hooks.PostToolUse // []) | unique)
            }
        }
    ' "$base_file" "$overlay_file" > "$output_file"; then
        print_error "Failed to merge Claude settings hooks"
        return 1
    fi
}

# =============================================================================
# Install-contract helpers (#325): mise.toml, Dockerfile OS packages, post.sh
# =============================================================================

# Header written when mise_toml_ensure has to create mise.toml itself. Kept in
# sync with templates/core/mise.toml.
readonly MISE_TOML_HEADER='# Runtime versions for this project, managed by mise (https://mise.jdx.dev).
# Edit a version, then run `mise install` (or rebuild the container).
# Setup never overwrites an entry you have changed.'

# awk program shared by mise_toml_ensure and mise_toml_has_key, so both apply
# one presence rule. Expects -v section=... -v key=...; scans line by line and
# leaves `present` (the key exists), `found` (the [section] header exists),
# `last`, `dotted` and `lines[]` for the caller's END block.
# shellcheck disable=SC2016  # awk program: $0 must stay literal
readonly MISE_TOML_AWK_SCAN='
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    {
        line = $0
        lines[NR] = line
        plain = line
        sub(/\r$/, "", plain)
        if (plain ~ /^[ \t]*\[\[/) {
            cur = "[[array]]"
            next
        }
        if (plain ~ /^[ \t]*\[[^][]+\][ \t]*(#.*)?$/) {
            name = plain
            sub(/^[ \t]*\[/, "", name)
            sub(/\][ \t]*(#.*)?$/, "", name)
            name = trim(name)
            gsub(/["\047]/, "", name)
            cur = name
            if (cur == section && !found) {
                found = 1
            }
            if (cur == section "." key) {
                present = 1
            }
        } else if (plain ~ /^[ \t]*[^#=[ \t][^=]*=/) {
            lhs = plain
            sub(/=.*/, "", lhs)
            lhs = trim(lhs)
            gsub(/["\047]/, "", lhs)
            if (cur == section && lhs == key) {
                present = 1
            }
            if (cur == "" && lhs == section "." key) {
                present = 1
            }
            if (cur == "" && index(lhs, section ".") == 1) {
                dotted = NR
            }
        }
        if (cur == section && plain !~ /^[ \t]*$/) {
            last = NR
        }
    }
'

# Ensure `key = value` exists in a section of mise.toml without a TOML parser.
# An existing key is never modified (whatever its value or spelling): bare or
# quoted ("..." or '...') key inside [section], a [section.key] table, or a
# top-level `section.key =` line all count as the developer's choice. When the
# section has no header but top-level `section.<k> =` lines exist, the new
# entry is inserted as a dotted key after the last of them (no [section]
# header is appended, which would redefine the table and break the TOML).
# Usage: mise_toml_ensure <mise_toml> <section> <key> <toml_value>
# Returns: 0 on success or when the key already exists; 1 on invalid
# arguments or a write failure (file left untouched).
# Side effect: sets the global MISE_TOML_CHANGED=true after a successful write
# (not when the existing key is kept).
mise_toml_ensure() {
    local mise_toml="${1:-}"
    local section="${2:-}"
    local key="${3:-}"
    local value="${4:-}"

    if [[ -z "$mise_toml" ]]; then
        print_error "mise_toml_ensure: missing mise.toml path"
        return 1
    fi
    case "$section" in
        tools|env|settings|tool_alias) ;;
        *)
            print_error "mise_toml_ensure: unsupported section '${section}' (tools, env, settings or tool_alias)"
            return 1
            ;;
    esac
    if [[ ! "$key" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]; then
        print_error "mise_toml_ensure: invalid key '${key}'"
        return 1
    fi
    if [[ -z "$value" ]] || [[ "$value" == *$'\n'* ]]; then
        print_error "mise_toml_ensure: value for '${key}' must be a non-empty single line"
        return 1
    fi

    if [[ ! -f "$mise_toml" ]]; then
        if ! printf '%s\n' "$MISE_TOML_HEADER" > "$mise_toml"; then
            print_error "Failed to create ${mise_toml}"
            return 1
        fi
    fi

    local temp_file
    if ! temp_file="$(mktemp "${mise_toml}.XXXXXX")"; then
        print_error "Failed to create a temporary file next to ${mise_toml}"
        return 1
    fi

    local rc=0
    awk -v section="$section" -v key="$key" -v value="$value" "${MISE_TOML_AWK_SCAN}"'
        END {
            if (present) {
                exit 3
            }
            if (found) {
                cr = (lines[last] ~ /\r$/) ? "\r" : ""
                for (i = 1; i <= NR; i++) {
                    print lines[i]
                    if (i == last) {
                        print key " = " value cr
                    }
                }
            } else if (dotted) {
                # Entries live as top-level dotted keys (no [section] header);
                # a new [section] table would redefine them (invalid TOML).
                cr = (lines[dotted] ~ /\r$/) ? "\r" : ""
                for (i = 1; i <= NR; i++) {
                    print lines[i]
                    if (i == dotted) {
                        print section "." key " = " value cr
                    }
                }
            } else {
                for (i = 1; i <= NR; i++) {
                    print lines[i]
                }
                if (NR > 0 && lines[NR] !~ /^[ \t\r]*$/) {
                    print ""
                }
                print "[" section "]"
                print key " = " value
            }
        }
    ' "$mise_toml" > "$temp_file" || rc=$?

    if [[ $rc -eq 3 ]]; then
        rm -f "$temp_file"
        print_info "Kept existing ${section}.${key} in $(basename "$mise_toml")"
        return 0
    fi
    if [[ $rc -ne 0 ]]; then
        rm -f "$temp_file"
        print_error "Failed to update ${mise_toml}"
        return 1
    fi

    if ! chmod 644 "$temp_file" || ! mv "$temp_file" "$mise_toml"; then
        rm -f "$temp_file"
        print_error "Failed to write ${mise_toml}"
        return 1
    fi
    # Global flag so callers (setup.sh add-module epilogue) can tell whether
    # anything was actually written during this run.
    MISE_TOML_CHANGED=true
    print_success "Added ${section}.${key} to $(basename "$mise_toml")"
}

# Report whether a key already exists in a section of mise.toml, using the same
# presence rule as mise_toml_ensure (bare or quoted key under [section], a
# [section.key] table, or a top-level `section.key =` line). Read-only: never
# creates or modifies the file.
# Usage: mise_toml_has_key <mise_toml> <section> <key>
# Returns: 0 when the key is present; 1 when it is absent or the file is
# missing; 2 on invalid arguments (with print_error).
mise_toml_has_key() {
    local mise_toml="${1:-}"
    local section="${2:-}"
    local key="${3:-}"

    if [[ -z "$mise_toml" ]]; then
        print_error "mise_toml_has_key: missing mise.toml path"
        return 2
    fi
    case "$section" in
        tools|env|settings|tool_alias) ;;
        *)
            print_error "mise_toml_has_key: unsupported section '${section}' (tools, env, settings or tool_alias)"
            return 2
            ;;
    esac
    if [[ ! "$key" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]]; then
        print_error "mise_toml_has_key: invalid key '${key}'"
        return 2
    fi

    [[ -f "$mise_toml" ]] || return 1

    local rc=0
    awk -v section="$section" -v key="$key" "${MISE_TOML_AWK_SCAN}"'
        END { exit(present ? 0 : 1) }
    ' "$mise_toml" || rc=$?
    return "$rc"
}

# Insert a marker-guarded apt-get block immediately above the first `SHELL`
# line of docker/Dockerfile.dev. OS packages only: runtimes belong in mise.toml.
# Usage: dockerfile_add_os_packages <dockerfile> <block_id> <package>...
# Returns: 0 on success, skip or missing anchor (warning); 1 on bad arguments
# or a write failure.
dockerfile_add_os_packages() {
    local dockerfile="${1:-}"
    local block_id="${2:-}"
    shift 2 || true
    local packages=("$@")

    if [[ ! "$block_id" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || [[ ${#packages[@]} -eq 0 ]]; then
        print_error "dockerfile_add_os_packages: need a block id ([a-z0-9_-]) and at least one package"
        return 1
    fi

    if [[ ! -f "$dockerfile" ]]; then
        print_warning "Dockerfile not found (${dockerfile}); add these packages manually: ${packages[*]}"
        return 0
    fi

    local marker_open="# >>> ${block_id} os-packages >>>"
    local marker_close="# <<< ${block_id} os-packages <<<"

    if grep -qxF "$marker_open" "$dockerfile"; then
        print_info "${block_id} OS packages already present in Dockerfile, skipping"
        return 0
    fi

    if ! grep -q '^SHELL ' "$dockerfile"; then
        print_warning "No SHELL line in ${dockerfile}; add these packages to an apt-get install yourself: ${packages[*]}"
        return 0
    fi

    local temp_file
    if ! temp_file="$(mktemp "${dockerfile}.XXXXXX")"; then
        print_error "Failed to create a temporary file next to ${dockerfile}"
        return 1
    fi

    local package_list="" package
    for package in "${packages[@]}"; do
        package_list+="${package} "
    done
    package_list="${package_list% }"

    if ! awk -v open="$marker_open" -v close_marker="$marker_close" -v pkgs="$package_list" '
        /^SHELL / && !inserted {
            n = split(pkgs, list, " ")
            print ""
            print open
            print "RUN apt-get update && apt-get install -y --no-install-recommends \\"
            for (i = 1; i <= n; i++) {
                print "    " list[i] " \\"
            }
            print "    && rm -rf /var/lib/apt/lists/*"
            print close_marker
            print ""
            inserted = 1
        }
        { print }
    ' "$dockerfile" > "$temp_file" \
        || ! chmod 644 "$temp_file" \
        || ! mv "$temp_file" "$dockerfile"; then
        rm -f "$temp_file"
        print_error "Failed to update ${dockerfile}"
        return 1
    fi
    print_success "Added ${block_id} OS packages to Dockerfile: ${packages[*]}"
}

# Add a marker-guarded block to post.sh, keeping the load-bearing order of the
# install blocks (mise -> Claude Code -> Codex CLI -> Claude Code plugins).
# The block body is read from stdin. When any <before_marker_line> already
# exists as an exact line, the block is inserted above the earliest one
# (including its dashed rule and the blank line above it); otherwise appended.
# Usage: post_sh_add_block <post_sh> <marker_line> [<before_marker_line>...] <<'EOF'
# Returns: 0 on success or skip (missing post.sh, marker present); 1 on write failure.
post_sh_add_block() {
    local post_sh="${1:-}"
    local marker_line="${2:-}"
    shift 2 || true
    local before_markers=("$@")

    if [[ -t 0 ]]; then
        print_error "post_sh_add_block: block body must be supplied on stdin"
        return 1
    fi

    local body
    body="$(cat)"

    if [[ ! -f "$post_sh" ]]; then
        return 0
    fi
    if [[ -z "$marker_line" ]]; then
        print_error "post_sh_add_block: missing marker line"
        return 1
    fi
    if grep -qxF "$marker_line" "$post_sh"; then
        return 0
    fi

    local rule='# -----------------------------------------------------------------------------'

    # Earliest line number among the "before" markers present in post.sh.
    local before target_line=0 found_line
    for before in "${before_markers[@]}"; do
        found_line="$(grep -nxF -- "$before" "$post_sh" | head -n 1 | cut -d: -f1 || true)"
        if [[ -n "$found_line" ]] && { [[ $target_line -eq 0 ]] || [[ $found_line -lt $target_line ]]; }; then
            target_line="$found_line"
        fi
    done

    # Move the insertion point above the dashed rule and one blank line.
    if [[ $target_line -gt 0 ]]; then
        if [[ $target_line -gt 1 ]] && [[ "$(sed -n "$((target_line - 1))p" "$post_sh")" == "$rule" ]]; then
            target_line=$((target_line - 1))
            if [[ $target_line -gt 1 ]] && [[ -z "$(sed -n "$((target_line - 1))p" "$post_sh")" ]]; then
                target_line=$((target_line - 1))
            fi
        fi
    fi

    local temp_file block_file
    if ! temp_file="$(mktemp "${post_sh}.XXXXXX")"; then
        print_error "Failed to create a temporary file next to ${post_sh}"
        return 1
    fi
    block_file="$(mktemp "${post_sh}.XXXXXX")" || { rm -f "$temp_file"; print_error "Failed to create a temporary file next to ${post_sh}"; return 1; }
    printf '\n%s\n%s\n%s\n%s\n' "$rule" "$marker_line" "$rule" "$body" > "$block_file"

    local ok=true
    if [[ $target_line -gt 0 ]]; then
        awk -v p="$target_line" '
            FNR == NR { block = block $0 "\n"; next }
            FNR == p { printf "%s", block }
            { print }
        ' "$block_file" "$post_sh" > "$temp_file" || ok=false
    else
        { cat "$post_sh" && cat "$block_file"; } > "$temp_file" || ok=false
    fi

    # cat into the existing file keeps its mode (post.sh is executable).
    if [[ "$ok" != true ]] || ! cat "$temp_file" > "$post_sh"; then
        rm -f "$temp_file" "$block_file"
        print_error "Failed to update ${post_sh}"
        return 1
    fi
    rm -f "$temp_file" "$block_file"
}

# Merge Zed project settings (.zed/settings.json) with deep object merge and
# set-union array merge. Inputs may be strict JSON or JSONC (// and /* */);
# the merged output is strict JSON and comments are not preserved.
# Usage: merge_zed_settings <base_file> <overlay_file> <output_file>
# Returns: 0 on success; 1 on missing base, unparseable input, or jq failure.
merge_zed_settings() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        rm -f "$output_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        cp "$base_file" "$output_file"
        return 0
    fi

    local base_json
    local overlay_json
    if ! base_json="$(mktemp)"; then
        print_error "Failed to create temporary file for Zed settings merge"
        rm -f "$output_file"
        return 1
    fi
    if ! overlay_json="$(mktemp)"; then
        print_error "Failed to create temporary file for Zed settings merge"
        rm -f "$base_json" "$output_file"
        return 1
    fi

    if ! _jsonc_to_json_file "$base_file" "$base_json"; then
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    if ! _jsonc_to_json_file "$overlay_file" "$overlay_json"; then
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    # Recursive deep merge: objects merge key-wise, arrays become a unique
    # (sorted) union, and scalars or mismatched types take the overlay.
    if ! jq -s '
        # Arrays are sets: sorted and deduped. An order-sensitive list must
        # ship a single positive entry.
        def zedmerge($a; $b):
            if ($a | type) == "object" and ($b | type) == "object" then
                reduce (($a | keys_unsorted) + ($b | keys_unsorted))[] as $k
                    ({};
                     .[$k] = (if ($a | has($k)) and ($b | has($k)) then zedmerge($a[$k]; $b[$k])
                              elif ($a | has($k)) then $a[$k]
                              else $b[$k] end))
            elif ($a | type) == "array" and ($b | type) == "array" then
                ($a + $b | unique)
            else
                $b
            end;
        zedmerge(.[0]; .[1])
    ' "$base_json" "$overlay_json" > "$output_file"; then
        print_error "Failed to merge Zed settings files"
        rm -f "$base_json" "$overlay_json" "$output_file"
        return 1
    fi

    rm -f "$base_json" "$overlay_json"
}

# Install one template flavor's Zed contributions into the target project.
# No-op unless Zed support is enabled for this run and the flavor ships a
# .zed/ directory. Always returns 0: a Zed failure must never abort a
# scaffold, and it must never damage the live files.
# Usage: apply_zed_assets <target_dir> <plugin_dir>
apply_zed_assets() {
    local target_dir="$1"
    local plugin_dir="$2"

    [[ "${ZED_ENABLED:-false}" == true ]] || return 0
    [[ -d "${plugin_dir}/.zed" ]] || return 0

    local overlay="${plugin_dir}/.zed/devcontainer.json"
    local target_devcontainer="${target_dir}/.devcontainer/devcontainer.json"
    local temp_file

    if [[ -f "$overlay" ]] && [[ -f "$target_devcontainer" ]]; then
        print_info "Merging Zed devcontainer customizations..."
        temp_file="${target_devcontainer}.zed.tmp"
        if merge_devcontainer_json "$target_devcontainer" "$overlay" "$temp_file"; then
            mv "$temp_file" "$target_devcontainer"
            print_success "Zed devcontainer customizations merged"
        else
            rm -f "$temp_file"
            print_warning "Zed devcontainer merge failed; $target_devcontainer unchanged"
        fi
    fi

    local fragment="${plugin_dir}/.zed/settings.json"
    local target_settings="${target_dir}/.zed/settings.json"

    if [[ -f "$fragment" ]]; then
        mkdir -p "${target_dir}/.zed"
        if [[ -f "$target_settings" ]]; then
            print_info "Merging Zed project settings..."
            temp_file="${target_settings}.tmp"
            if merge_zed_settings "$target_settings" "$fragment" "$temp_file"; then
                mv "$temp_file" "$target_settings"
                print_success "Zed project settings merged"
            else
                rm -f "$temp_file"
                print_warning "Zed settings merge failed; $target_settings unchanged"
            fi
        else
            # Normalize the fragment through the same unique/sort pass a
            # later merge would apply (self-merge: merging a document with
            # itself is a no-op on content but sorts and dedups its arrays)
            # before installing it. Without this, the first contributor's
            # raw, as-authored array order would differ from the order any
            # second plugin_post_copy run produces by merging the same
            # fragment again, which is a spurious (non-content) change that
            # breaks idempotency. Falls back to a raw copy if normalization
            # fails for any reason. Either copy can fail (unsafe destination,
            # non-regular source, `cp` error); check it so a failure warns
            # instead of aborting the scaffold under `set -e`.
            local normalized="${target_settings}.seed.tmp"
            local seeded=false
            if merge_zed_settings "$fragment" "$fragment" "$normalized"; then
                copy_with_confirm "$normalized" "$target_settings" && seeded=true
                rm -f "$normalized"
            else
                rm -f "$normalized"
                copy_with_confirm "$fragment" "$target_settings" && seeded=true
            fi
            if [[ "$seeded" == true ]]; then
                print_success "Created .zed/settings.json"
            else
                print_warning "Failed to create $target_settings"
            fi
        fi
    fi

    return 0
}

# =============================================================================
# Docker Compose Utility Functions
# =============================================================================

# Merge docker-compose.yml files (add services and volumes from overlay)
# Usage: merge_docker_compose_services <base_file> <overlay_file> <output_file>
merge_docker_compose_services() {
    local base_file="$1"
    local overlay_file="$2"
    local output_file="$3"

    if [[ ! -f "$base_file" ]]; then
        print_error "Base file not found: $base_file"
        return 1
    fi

    if [[ ! -f "$overlay_file" ]]; then
        print_error "Overlay file not found: $overlay_file"
        return 1
    fi

    # Check if yq is available for direct YAML processing
    local use_yq=false
    if command -v yq &> /dev/null; then
        use_yq=true
        # The sentinel swap below is only lossless when the inputs never contain
        # the sentinel text themselves; otherwise use the non-yq merge.
        if grep -qE 'tarnishedph-|-hptarnished' "$base_file" "$overlay_file" 2> /dev/null; then
            print_warning "Input already contains the placeholder sentinel; merging compose files without yq"
            use_yq=false
        fi
    fi

    if [[ "$use_yq" == true ]]; then
        # Use yq for YAML merge. Overlays still carry unrendered {{NAME}}
        # placeholders, and a line starting with "{" opens a YAML flow mapping
        # that yq (go-yaml) rejects. Swap each placeholder for a YAML-safe
        # sentinel in private temp copies, merge those, then restore. The
        # sentinel is delimited by "-", which is outside the NAME class, so a
        # restore match can never run across adjacent placeholders.
        local yq_base="" yq_overlay="" yq_merged=""
        local yq_status=0
        yq_base=$(mktemp "${output_file}.XXXXXX") \
            && yq_overlay=$(mktemp "${output_file}.XXXXXX") \
            && yq_merged=$(mktemp "${output_file}.XXXXXX") || yq_status=2
        if [[ "$yq_status" -eq 0 ]]; then
            if ! sed -E 's/\{\{([A-Za-z0-9_]+)\}\}/tarnishedph-\1-hptarnished/g' "$base_file" > "$yq_base" \
                || ! sed -E 's/\{\{([A-Za-z0-9_]+)\}\}/tarnishedph-\1-hptarnished/g' "$overlay_file" > "$yq_overlay" \
                || ! yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1)' "$yq_base" "$yq_overlay" > "$yq_merged" \
                || ! sed -E 's/tarnishedph-([A-Za-z0-9_]+)-hptarnished/{{\1}}/g' "$yq_merged" > "$output_file"; then
                yq_status=1
            fi
        fi
        [[ -n "$yq_base" ]] && rm -f "$yq_base"
        [[ -n "$yq_overlay" ]] && rm -f "$yq_overlay"
        [[ -n "$yq_merged" ]] && rm -f "$yq_merged"
        if [[ "$yq_status" -eq 2 ]]; then
            print_error "Failed to create temporary files for docker-compose merge"
            return 1
        elif [[ "$yq_status" -ne 0 ]]; then
            print_error "Failed to merge docker-compose files with yq"
            return 1
        fi
    else
        # Fallback: Extract and merge services/volumes sections

        # Read base file
        local base_content
        base_content=$(cat "$base_file")

        # Extract services from overlay (skip the 'services:' header line)
        local overlay_services
        overlay_services=$(sed -n '/^services:/,/^volumes:/{ /^services:/d; /^volumes:/d; p; }' "$overlay_file")

        # Extract volumes from overlay (skip the 'volumes:' header line)
        local overlay_volumes
        overlay_volumes=$(sed -n '/^volumes:/,/^[a-z]/{ /^volumes:/d; /^[a-z]/d; p; }' "$overlay_file")
        # Handle case where volumes is at the end of file
        if [[ -z "$overlay_volumes" ]]; then
            overlay_volumes=$(sed -n '/^volumes:/,$ { /^volumes:/d; p; }' "$overlay_file")
        fi

        # Check if base already has volumes section
        if grep -q "^volumes:" "$base_file"; then
            # Insert services before volumes section, add volumes at the end
            {
                sed '/^volumes:/,$d' "$base_file"
                echo "$overlay_services"
                echo ""
                echo "volumes:"
                sed -n '/^volumes:/,$ { /^volumes:/d; p; }' "$base_file"
                echo "$overlay_volumes"
            } > "$output_file"
        else
            # Append services and volumes sections
            {
                cat "$base_file"
                echo ""
                echo "$overlay_services"
                echo ""
                echo "volumes:"
                echo "$overlay_volumes"
            } > "$output_file"
        fi
    fi
}

# =============================================================================
# File Utility Functions
# =============================================================================

# Copy a directory recursively with error handling
# Usage: copy_template_dir <source_dir> <target_dir>
copy_template_dir() {
    local source_dir="$1"
    local target_dir="$2"

    if [[ ! -d "$source_dir" ]]; then
        print_error "Source directory not found: $source_dir"
        return 1
    fi

    cp -r "$source_dir" "$target_dir"
}

# Make all shell scripts in a directory executable
# Usage: make_scripts_executable <directory>
make_scripts_executable() {
    local directory="$1"

    if [[ -d "$directory" ]]; then
        find "$directory" -name "*.sh" -type f -exec chmod +x {} \; 2>/dev/null || true
    fi
}

# =============================================================================
# Placeholder Utility Functions
# =============================================================================

# Escape a string for use as the replacement text of a `sed s|…|…|` command.
# Backslash must go first, then the `|` delimiter (which would otherwise end
# the replacement and let the rest be read as sed flags or commands) and `&`
# (which sed expands to the whole match).
#
# Usage: sed_escape_replacement <string>
sed_escape_replacement() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//|/\\|}"
    s="${s//&/\\&}"
    printf '%s' "$s"
}

# Replace placeholders in files
#
# The three identifier arguments (#335) render .tarnished/agent-profile.json's
# primary_agent_id / review_agent_id / installed_agents. installed_agents is
# a space-separated id list rendered as the fragment `a", "b` inside the
# template's ["{{AI_INSTALLED_AGENTS}}"]. Every id is validated against the
# agent definition (review may also be "none"); an invalid id renders
# nothing and returns 1.
#
# Usage: replace_placeholders <target_dir> <project_name> [ai_profile] [primary_agent]
#            [review_agent] [primary_agent_id] [review_agent_id] [installed_agents]
replace_placeholders() {
    local target_dir="$1"
    local project_name="$2"
    local ai_profile="${3:-claude-main}"
    local primary_agent="${4:-Claude Code}"
    local review_agent="${5:-Manual review}"
    local primary_agent_id="${6:-claude}"
    local review_agent_id="${7:-${AGENT_REVIEW_NONE}}"
    local installed_agents="${8:-claude}"

    local -a installed_ids=()
    read -r -a installed_ids <<< "$installed_agents"
    local id
    for id in "$primary_agent_id" "${installed_ids[@]}"; do
        if ! agent_is_known "$id"; then
            print_error "replace_placeholders: invalid agent id '${id}'; refusing to render"
            return 1
        fi
    done
    if [[ "$review_agent_id" != "$AGENT_REVIEW_NONE" ]] && ! agent_is_known "$review_agent_id"; then
        print_error "replace_placeholders: invalid agent id '${review_agent_id}'; refusing to render"
        return 1
    fi
    if [[ ${#installed_ids[@]} -eq 0 ]]; then
        print_error "replace_placeholders: invalid agent id ''; refusing to render"
        return 1
    fi
    # Pre-quoted JSON fragment built only from definition-validated ids.
    local installed_fragment
    installed_fragment="$(printf '%s", "' "${installed_ids[@]}")"
    installed_fragment="${installed_fragment%\", \"}"

    # Every value below is interpolated into a `sed` program. A newline
    # cannot appear in a replacement at all, and an unescaped `|` would
    # terminate the `s|…|…|` command so the remainder is parsed as sed
    # flags or commands (`w FILE` writes an arbitrary file, `e` executes
    # the pattern space). Reject newlines and escape the rest; fail closed
    # rather than render a corrupted tree.
    local v
    for v in "$project_name" "$ai_profile" "$primary_agent" "$review_agent"; do
        if [[ "$v" == *$'\n'* ]]; then
            print_error "replace_placeholders: value contains a newline; refusing to render"
            return 1
        fi
    done

    local project_name_esc ai_profile_esc primary_agent_esc review_agent_esc
    project_name_esc="$(sed_escape_replacement "$project_name")"
    ai_profile_esc="$(sed_escape_replacement "$ai_profile")"
    primary_agent_esc="$(sed_escape_replacement "$primary_agent")"
    review_agent_esc="$(sed_escape_replacement "$review_agent")"

    print_info "Replacing placeholders with project name: ${project_name}"

    # Files to process
    local files=(
        "${target_dir}/.devcontainer/devcontainer.json"
        "${target_dir}/.devcontainer/scripts/post.sh"
        "${target_dir}/docker/Dockerfile.dev"
        "${target_dir}/docker-compose.yml"
        "${target_dir}/docker-compose.postgresql.yml"
        "${target_dir}/docker-compose.mysql.yml"
        "${target_dir}/docker-compose.redis.yml"
        "${target_dir}/docker-compose.celery.yml"
        "${target_dir}/docker-compose.godot-gui.yml"
        "${target_dir}/.tarnished/agent-profile.json"
        "${target_dir}/.tarnished/workflows/README.md"
        "${target_dir}/.tarnished/workflows/issue.md"
        "${target_dir}/.tarnished/workflows/design.md"
        "${target_dir}/.tarnished/workflows/implement.md"
        "${target_dir}/.tarnished/workflows/review.md"
        "${target_dir}/.tarnished/workflows/pr.md"
        "${target_dir}/CLAUDE.md"
        "${target_dir}/AGENTS.md"
    )

    for file in "${files[@]}"; do
        if [[ -f "$file" ]]; then
            # Use sed to replace placeholder (using | delimiter for safety)
            if [[ "$(uname)" == "Darwin" ]]; then
                # macOS
                sed -i '' "s|{{PROJECT_NAME}}|${project_name_esc}|g" "$file"
                sed -i '' "s|{{AI_PROFILE}}|${ai_profile_esc}|g" "$file"
                sed -i '' "s|{{AI_PRIMARY_AGENT}}|${primary_agent_esc}|g" "$file"
                sed -i '' "s|{{AI_REVIEW_AGENT}}|${review_agent_esc}|g" "$file"
                sed -i '' "s|{{AI_PRIMARY_AGENT_ID}}|${primary_agent_id}|g" "$file"
                sed -i '' "s|{{AI_REVIEW_AGENT_ID}}|${review_agent_id}|g" "$file"
                sed -i '' "s|{{AI_INSTALLED_AGENTS}}|${installed_fragment}|g" "$file"
            else
                # Linux
                sed -i "s|{{PROJECT_NAME}}|${project_name_esc}|g" "$file"
                sed -i "s|{{AI_PROFILE}}|${ai_profile_esc}|g" "$file"
                sed -i "s|{{AI_PRIMARY_AGENT}}|${primary_agent_esc}|g" "$file"
                sed -i "s|{{AI_REVIEW_AGENT}}|${review_agent_esc}|g" "$file"
                sed -i "s|{{AI_PRIMARY_AGENT_ID}}|${primary_agent_id}|g" "$file"
                sed -i "s|{{AI_REVIEW_AGENT_ID}}|${review_agent_id}|g" "$file"
                sed -i "s|{{AI_INSTALLED_AGENTS}}|${installed_fragment}|g" "$file"
            fi
        fi
    done

    print_success "Placeholders replaced"
}

# =============================================================================
# Gitignore Utility Functions
# =============================================================================

# Update .gitignore with common entries
# Usage: update_gitignore <target_dir>
update_gitignore() {
    local target_dir="$1"
    local gitignore_file="${target_dir}/.gitignore"

    print_info "Updating .gitignore..."

    # Create .gitignore if it doesn't exist
    if [[ ! -f "$gitignore_file" ]]; then
        touch "$gitignore_file"
    fi

    # Normalize trailing newline so block separators land on their own line
    if [[ -s "$gitignore_file" ]] && [[ -n "$(tail -c1 "$gitignore_file")" ]]; then
        echo "" >> "$gitignore_file"
    fi

    # Block 1: Claude Code whitelist — ignore .claude/* and allow project-tracked subdirs/files
    if ! grep -q "^# Claude Code (track project configs only)$" "$gitignore_file" 2>/dev/null; then
        {
            echo ""
            echo "# Claude Code (track project configs only)"
            echo ".claude/*"
            echo "!.claude/commands/"
            echo "!.claude/skills/"
            echo "!.claude/scripts/"
            echo "!.claude/agents/"
            echo "!.claude/rules/"
            echo "!.claude/hooks/"
            echo "!.claude/settings.json"
        } >> "$gitignore_file"
    fi

    # Block 2: Serena MCP working files
    if ! grep -q "^# Serena MCP working files$" "$gitignore_file" 2>/dev/null; then
        {
            echo ""
            echo "# Serena MCP working files"
            echo ".serena/"
        } >> "$gitignore_file"
    fi

    # Block 3: Local screenshots (manual UI testing)
    if ! grep -q "^# Local screenshots (manual UI testing)$" "$gitignore_file" 2>/dev/null; then
        {
            echo ""
            echo "# Local screenshots (manual UI testing)"
            echo "screenshots/"
        } >> "$gitignore_file"
    fi

    print_success ".gitignore updated"
}

# =============================================================================
# Shared Agent Assets (#335)
# =============================================================================

# Target of the last install_shared_agent_assets call in this run, so a
# second agent that reads the shared assets copies nothing.
SHARED_AGENT_ASSETS_TARGET=""

# Install the vendor-neutral shared agent assets (AGENTS.md and
# .agents/skills) when <agent_id> reads them. Every agent plugin calls this
# unconditionally with its own id; the definition's reads_shared column
# decides. The sources stay under templates/${SHARED_AGENT_ASSETS_SOURCE}/
# because relocating them would freeze or delete installed skills through
# the refresh ownership rules. Both paths are manifest-excluded.
#
# Usage: install_shared_agent_assets <target_dir> <agent_id> <templates_root>
install_shared_agent_assets() {
    local target_dir="$1" agent_id="$2" templates_root="$3"
    [[ "$(agent_field "$agent_id" reads_shared 2>/dev/null)" == true ]] || return 0
    [[ "$SHARED_AGENT_ASSETS_TARGET" != "$target_dir" ]] || return 0

    local source_dir="${templates_root}/${SHARED_AGENT_ASSETS_SOURCE}"
    if [[ ! -f "${source_dir}/AGENTS.md" ]] || [[ ! -d "${source_dir}/.agents/skills" ]]; then
        print_warning "shared agent assets not found under ${templates_root}; skipping AGENTS.md/.agents/skills"
        return 0
    fi

    print_info "Copying shared agent assets (AGENTS.md, .agents/skills)..."
    copy_with_confirm "${source_dir}/AGENTS.md" "${target_dir}/AGENTS.md"
    mkdir -p "${target_dir}/.agents"
    copy_dir_with_confirm "${source_dir}/.agents/skills" "${target_dir}/.agents/skills"
    SHARED_AGENT_ASSETS_TARGET="$target_dir"
    print_success "Shared agent assets copied"
}

# Append the marker-guarded .agents gitignore block when <agent_id> reads the
# shared assets. The marker and contents are unchanged from the block the
# Codex plugin wrote before #335 (changing the marker would re-append it in
# existing projects).
#
# Usage: ensure_shared_agent_gitignore <target_dir> <agent_id>
ensure_shared_agent_gitignore() {
    local target_dir="$1" agent_id="$2"
    [[ "$(agent_field "$agent_id" reads_shared 2>/dev/null)" == true ]] || return 0

    local gitignore="${target_dir}/.gitignore"
    touch "$gitignore"
    if [[ -s "$gitignore" ]] && [[ -n "$(tail -c1 "$gitignore")" ]]; then
        echo "" >> "$gitignore"
    fi
    if ! grep -q "^# Codex Agent Skills (track shared workflow skills)$" "$gitignore" 2>/dev/null; then
        {
            echo ""
            echo "# Codex Agent Skills (track shared workflow skills)"
            echo ".agents/*"
            echo "!.agents/skills/"
            echo "!.agents/skills/**"
        } >> "$gitignore"
    fi
}

# =============================================================================
# TTY Utility Functions
# =============================================================================

# Check if /dev/tty is available for interactive input
# This is essential for curl | bash execution where stdin is piped
# Returns 0 if available, 1 if not
check_tty_available() {
    # Check if /dev/tty exists and is a character device
    if [[ ! -c /dev/tty ]]; then
        return 1
    fi

    # Try to open /dev/tty for reading
    if ! { exec 3< /dev/tty; } 2>/dev/null; then
        return 1
    fi

    # Close the test file descriptor
    exec 3<&-
    return 0
}

# Show error message when interactive mode is not available
# Provides helpful guidance for non-interactive execution
show_interactive_mode_error() {
    print_error "Interactive mode is not available"
    echo ""
    echo "This appears to be a non-interactive environment (e.g., piped input, CI/CD)."
    echo ""
    echo "To run in non-interactive mode, specify all required options:"
    echo ""
    echo "  curl -fsSL <url>/setup.sh | bash -s -- --lang node my-project -y"
    echo "  curl -fsSL <url>/setup.sh | bash -s -- --lang python --postgresql my-app -y"
    echo ""
    echo "Available options:"
    echo "  --lang <language>     Select language(s): rust, python, node, deno, go, latex, godot"
    echo "  --postgresql          Include PostgreSQL database service"
    echo "  --mysql               Include MySQL database service"
    echo "  --redis               Include Redis cache/broker service"
    echo "  --celery              Include Celery task queue (requires Python)"
    echo "  --primary <agent>     Primary agent: $(agent_ids_text)"
    echo "  --reviewer <agent>    External reviewer: $(agent_ids_text "$AGENT_REVIEW_NONE")"
    local agent_id
    while IFS= read -r agent_id; do
        printf '  %-21s Install %s (optional agent)\n' "--${agent_id}" "$(agent_field "$agent_id" display)"
    done < <(agent_optional_ids)
    echo "  --github-actions      Include GitHub Project integration"
    echo "  -y, --yes             Skip confirmation prompts (required for non-interactive)"
    echo ""
    echo "For full options, see: ./setup.sh --help"
}

# =============================================================================
# Validation Utility Functions
# =============================================================================

# Validate project name (alphanumeric, hyphens, underscores)
# Usage: validate_project_name <name>
validate_project_name() {
    local name="$1"

    # Check if empty
    if [[ -z "$name" ]]; then
        print_error "Project name cannot be empty"
        return 1
    fi

    # Check for valid characters (alphanumeric, hyphens, underscores)
    if [[ ! "$name" =~ ^[a-zA-Z][a-zA-Z0-9_-]*$ ]]; then
        print_error "Project name must start with a letter and contain only letters, numbers, hyphens, and underscores"
        return 1
    fi

    # Check length
    if [[ ${#name} -gt 64 ]]; then
        print_error "Project name must be 64 characters or less"
        return 1
    fi

    return 0
}

# =============================================================================
# Interactive Prompt Utility Functions
# =============================================================================

# Prompt for input with default value
# Usage: prompt_input "Enter value" "default"
prompt_input() {
    local prompt="$1"
    local default="$2"
    local result

    if [[ -n "$default" ]]; then
        echo -n "$prompt [$default]: " > /dev/tty
    else
        echo -n "$prompt: " > /dev/tty
    fi

    IFS='' read -r result < /dev/tty
    if [[ -z "$result" ]]; then
        result="$default"
    fi

    echo "$result"
}

# Prompt for yes/no confirmation
# Usage: confirm "Continue?" "y"
confirm() {
    local prompt="$1"
    local default="${2:-n}"
    local response

    if [[ "$default" == "y" ]]; then
        echo -n "$prompt [Y/n]: " > /dev/tty
    else
        echo -n "$prompt [y/N]: " > /dev/tty
    fi

    IFS='' read -r response < /dev/tty

    case "$response" in
        [yY]|[yY][eE][sS]) return 0 ;;
        [nN]|[nN][oO]) return 1 ;;
        "") [[ "$default" == "y" ]] && return 0 || return 1 ;;
        *) return 1 ;;
    esac
}

# Prompt for selection from options
# Usage: prompt_select "Select option" "option1 option2 option3" "option1"
prompt_select() {
    local prompt="$1"
    local options_str="$2"
    local default="$3"

    # Convert space-separated string to array
    local -a options=($options_str)
    local count=${#options[@]}

    echo "$prompt:" > /dev/tty
    for i in "${!options[@]}"; do
        local marker=""
        if [[ "${options[$i]}" == "$default" ]]; then
            marker=" (default)"
        fi
        echo "  $((i+1)). ${options[$i]}${marker}" > /dev/tty
    done

    while true; do
        echo -n "Enter number [1-$count]: " > /dev/tty
        local response
        IFS='' read -r response < /dev/tty

        if [[ -z "$response" && -n "$default" ]]; then
            echo "$default"
            return 0
        fi

        if [[ "$response" =~ ^[0-9]+$ ]] && [[ "$response" -ge 1 ]] && [[ "$response" -le "$count" ]]; then
            echo "${options[$((response-1))]}"
            return 0
        fi

        echo "Invalid selection. Please enter a number between 1 and $count." > /dev/tty
    done
}

# Prompt for multi-selection from options
# Usage: result=$(prompt_multiselect "Select options" "option1 option2 option3" "option1 option2")
prompt_multiselect() {
    local prompt="$1"
    local options_str="$2"
    local defaults_str="$3"

    # Convert space-separated string to array
    local -a options=($options_str)
    local -a defaults=($defaults_str)
    local count=${#options[@]}

    # Create associative array for defaults
    declare -A default_map
    for d in "${defaults[@]}"; do
        default_map["$d"]=1
    done

    echo "$prompt (comma-separated numbers, or 'all'/'none'):" > /dev/tty
    for i in "${!options[@]}"; do
        local marker=""
        if [[ -n "${default_map[${options[$i]}]:-}" ]]; then
            marker=" *"
        fi
        echo "  $((i+1)). ${options[$i]}${marker}" > /dev/tty
    done

    echo -n "Enter selection: " > /dev/tty
    local response
    IFS='' read -r response < /dev/tty

    # Handle special cases
    if [[ -z "$response" ]]; then
        echo "$defaults_str"
        return 0
    fi

    if [[ "$response" == "all" ]]; then
        echo "$options_str"
        return 0
    fi

    if [[ "$response" == "none" ]]; then
        echo ""
        return 0
    fi

    # Parse comma-separated numbers
    local -a selected=()
    IFS=',' read -ra nums <<< "$response"
    for num in "${nums[@]}"; do
        num=$(echo "$num" | tr -d ' ')
        if [[ "$num" =~ ^[0-9]+$ ]] && [[ "$num" -ge 1 ]] && [[ "$num" -le "$count" ]]; then
            selected+=("${options[$((num-1))]}")
        fi
    done

    echo "${selected[*]}"
}

# =============================================================================
# Monorepo Utility Functions (#263)
# =============================================================================
#
# Helpers for the monorepo / add-module flows in setup.sh. The schema and
# function contracts are documented in
# docs/design/shared/api-spec.md :: "scripts/lib/common.sh — monorepo helpers"
# and docs/design/shared/data-model.md :: "modules.json schema".
#
# All helpers below assume `jq` is installed (already a hard dependency of
# setup.sh — checked in check_dependencies).

# Maximum modules.json schema version this version of setup.sh understands.
# Bump when introducing breaking changes to the schema.
readonly MODULES_JSON_SUPPORTED_VERSION=1

# Detect whether the given directory is an existing monorepo target
# (i.e., contains a modules.json registry).
# Usage: detect_existing_monorepo <target_dir>
# Returns: 0 if modules.json is present, 1 otherwise.
detect_existing_monorepo() {
    local target_dir="$1"
    [[ -f "${target_dir}/modules.json" ]]
}

# Validate a module name. Same character set as project names, but with
# stricter constraints (lowercase only, length 50, no leading digit) to
# keep paths and compose service names predictable.
# Usage: validate_module_name <name>
# Returns: 0 if valid, 1 otherwise. Emits an error on stderr on failure.
validate_module_name() {
    local name="$1"

    if [[ -z "$name" ]]; then
        print_error "Module name cannot be empty"
        return 1
    fi

    if [[ ${#name} -gt 50 ]]; then
        print_error "Module name '$name' exceeds 50 characters"
        return 1
    fi

    if [[ ! "$name" =~ ^[a-z][a-z0-9_-]*$ ]]; then
        print_error "Module name '$name' must match ^[a-z][a-z0-9_-]*$ (lowercase, alnum/-/_, no leading digit)"
        return 1
    fi

    return 0
}

# Read modules.json and stream the parsed top-level object to stdout via jq.
# Rejects unknown major schema versions with a clear error.
# Usage: read_modules_json <target_dir>
# Returns: 0 on success (object to stdout), 1 on parse / version error.
read_modules_json() {
    local target_dir="$1"
    local file="${target_dir}/modules.json"

    if [[ ! -f "$file" ]]; then
        print_error "modules.json not found at: $file"
        return 1
    fi

    local version
    if ! version=$(jq -r '.version // 0' "$file" 2>/dev/null); then
        print_error "modules.json parse failed (invalid JSON): $file"
        return 1
    fi

    if ! [[ "$version" =~ ^[0-9]+$ ]] || [[ "$version" -lt 1 ]]; then
        print_error "modules.json missing required 'version' field"
        return 1
    fi

    if [[ "$version" -gt "$MODULES_JSON_SUPPORTED_VERSION" ]]; then
        print_error "Unsupported modules.json version: $version (max supported: $MODULES_JSON_SUPPORTED_VERSION). Upgrade setup.sh."
        return 1
    fi

    cat "$file"
}

# Atomically rewrite modules.json by passing the current contents through a
# jq filter and replacing the file. Uses tmp + mv so a SIGINT mid-write
# leaves the original intact. Extra arguments (e.g. `--arg`, `--argjson`)
# are forwarded to jq for safe value injection (Suggestion #7 from #263
# review).
# Usage: write_modules_json <target_dir> <jq_filter> [<extra_jq_args>...]
write_modules_json() {
    local target_dir="$1"
    local jq_filter="$2"
    shift 2
    local file="${target_dir}/modules.json"
    local tmp="${file}.tmp"

    if ! jq "$@" "$jq_filter" "$file" > "$tmp"; then
        print_error "Failed to apply jq filter to modules.json"
        rm -f "$tmp"
        return 1
    fi

    mv "$tmp" "$file"
}

# Look up a module by name. Pure read (no mutation).
# Usage: find_module_by_name <target_dir> <name>
# Returns: 0 if a module with that name exists, 1 otherwise.
find_module_by_name() {
    local target_dir="$1"
    local name="$2"
    local file="${target_dir}/modules.json"

    [[ -f "$file" ]] || return 1
    jq -e --arg n "$name" '.modules[] | select(.name == $n)' "$file" >/dev/null 2>&1
}

# Stream module names to stdout, one per line.
# Usage: list_module_names <target_dir>
list_module_names() {
    local target_dir="$1"
    local file="${target_dir}/modules.json"

    [[ -f "$file" ]] || return 0
    jq -r '.modules[].name' "$file" 2>/dev/null
}

# Recover the canonical project name from an existing target's
# docker-compose.yml. Used by add-module so that the new module's
# generated content (CLAUDE.md placeholders, service compose
# substitution, etc.) uses the same name as the original `--monorepo`
# init even if the user typed a different value or the directory was
# renamed (Warning #4 from #263 review).
#
# The dev container service (always written first by templates/core/
# docker-compose.yml) has its name unprefixed, so we take the first
# top-level service key.
derive_project_name_from_compose() {
    local target_dir="$1"
    local file="${target_dir}/docker-compose.yml"

    [[ -f "$file" ]] || return 1

    local first
    first=$(list_existing_compose_services "$target_dir" | head -1)
    if [[ -z "$first" ]]; then
        return 1
    fi
    printf '%s' "$first"
}

# Append a module entry to modules.json. Refuses to overwrite an existing
# entry — caller must call find_module_by_name + handle the overwrite
# prompt before invoking this with a colliding name.
# Usage: add_module_entry <target_dir> <name> <lang> [<services_csv>]
# Returns: 0 on success, 2 on duplicate name, 1 on other error.
add_module_entry() {
    local target_dir="$1"
    local name="$2"
    local lang="$3"
    local services_csv="${4:-}"

    if find_module_by_name "$target_dir" "$name"; then
        return 2
    fi

    # Build the services array from a comma-separated list (may be empty).
    local services_json='[]'
    if [[ -n "$services_csv" ]]; then
        services_json=$(printf '%s' "$services_csv" | jq -R 'split(",") | map(select(length > 0))')
    fi

    write_modules_json "$target_dir" \
        '.modules += [{name: $name, path: $name, language: $lang, services: $svcs}]' \
        --arg name "$name" --arg lang "$lang" --argjson svcs "$services_json"
}

# Replace an existing module entry in-place. Updates only the known fields
# (`path`, `language`, `services`) so any forward-compatible per-module
# keys the user may have added (e.g. `commands`, `version_file`) are
# preserved across the rewrite (Warning #6 from #263 review).
# Usage: replace_module_entry <target_dir> <name> <lang> [<services_csv>]
# Returns: 0 on success, 1 on error.
replace_module_entry() {
    local target_dir="$1"
    local name="$2"
    local lang="$3"
    local services_csv="${4:-}"

    local services_json='[]'
    if [[ -n "$services_csv" ]]; then
        services_json=$(printf '%s' "$services_csv" | jq -R 'split(",") | map(select(length > 0))')
    fi

    # `. + {…}` merges the right-hand object onto the existing entry,
    # overwriting only the listed keys. Unknown keys in `.` are kept.
    write_modules_json "$target_dir" \
        '.modules |= map(if .name == $name then . + {path: $name, language: $lang, services: $svcs} else . end)' \
        --arg name "$name" --arg lang "$lang" --argjson svcs "$services_json"
}

# List the docker-compose service ids currently defined in the target's
# docker-compose.yml. Used by add-module to offer only un-added services.
# Usage: list_existing_compose_services <target_dir>
list_existing_compose_services() {
    local target_dir="$1"
    local file="${target_dir}/docker-compose.yml"

    [[ -f "$file" ]] || return 0

    # Compose service keys are 4-space-indented under a top-level `services:`.
    # This light grep keeps us free of yq as a hard dep.
    awk '
        /^services:[[:space:]]*$/ { in_services = 1; next }
        /^[a-zA-Z]/ && !/^[[:space:]]/ { in_services = 0 }
        in_services && /^  [a-zA-Z][a-zA-Z0-9_-]*:[[:space:]]*$/ {
            sub(/^  /, ""); sub(/:[[:space:]]*$/, ""); print
        }
    ' "$file"
}

# Prompt the user (interactive only) whether they want monorepo mode.
# Echoes "true" or "false" on stdout.
# Usage: result=$(prompt_monorepo_mode)
prompt_monorepo_mode() {
    echo "" > /dev/tty
    echo -n "Monorepo configuration? (y/n) [n]: " > /dev/tty
    local response
    IFS='' read -r response < /dev/tty

    if [[ "$response" =~ ^[Yy] ]]; then
        echo "true"
    else
        echo "false"
    fi
}

# Interactive module dialogue loop. Mutates the global MODULES array,
# appending each accepted "name:lang" entry. Empty name terminates.
# At least one module is required (re-prompts if user terminates with 0
# entries).
# Usage: prompt_module_loop  (operates on global MODULES)
# Globals required: AVAILABLE_LANGUAGES (set by setup.sh)
prompt_module_loop() {
    echo "" > /dev/tty
    print_info "Define monorepo modules. Enter an empty module name to finish."
    print_info "Available languages: ${AVAILABLE_LANGUAGES[*]}"

    local idx=$((${#MODULES[@]} + 1))
    while true; do
        echo "" > /dev/tty
        echo -n "Module $idx name (empty to finish): " > /dev/tty
        local name
        IFS='' read -r name < /dev/tty

        if [[ -z "$name" ]]; then
            if [[ ${#MODULES[@]} -eq 0 ]]; then
                print_warning "At least one module is required"
                continue
            fi
            break
        fi

        if ! validate_module_name "$name"; then
            continue
        fi

        # Reject duplicates within this batch.
        local dup=false
        local existing
        for existing in "${MODULES[@]}"; do
            if [[ "${existing%%:*}" == "$name" ]]; then
                print_warning "Module '$name' already declared in this run"
                dup=true
                break
            fi
        done
        if [[ "$dup" == true ]]; then
            continue
        fi

        echo -n "Module $idx language (${AVAILABLE_LANGUAGES[*]}): " > /dev/tty
        local lang
        IFS='' read -r lang < /dev/tty

        local valid=false
        local available
        for available in "${AVAILABLE_LANGUAGES[@]}"; do
            if [[ "$available" == "$lang" ]]; then
                valid=true
                break
            fi
        done
        if [[ "$valid" != true ]]; then
            print_warning "Unknown language '$lang' (available: ${AVAILABLE_LANGUAGES[*]})"
            continue
        fi

        MODULES+=("$name:$lang")
        print_success "Added module: $name ($lang)"
        idx=$((idx + 1))
    done
}

# Single-shot prompt for one module name + language (used by add-module).
# Echoes "name:lang" on stdout.
# Globals required: AVAILABLE_LANGUAGES
prompt_add_module() {
    local name lang

    while true; do
        echo "" > /dev/tty
        echo -n "Module name: " > /dev/tty
        IFS='' read -r name < /dev/tty
        if validate_module_name "$name"; then
            break
        fi
    done

    while true; do
        echo -n "Module language (${AVAILABLE_LANGUAGES[*]}): " > /dev/tty
        IFS='' read -r lang < /dev/tty
        local available
        for available in "${AVAILABLE_LANGUAGES[@]}"; do
            if [[ "$available" == "$lang" ]]; then
                echo "${name}:${lang}"
                return 0
            fi
        done
        print_warning "Unknown language '$lang' (available: ${AVAILABLE_LANGUAGES[*]})"
    done
}
