# API Specification: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

## Endpoints / Functions (delta)

| Name | Method/Signature | Description |
| --- | --- | --- |
| `review-agy.sh` | `--probe` \| `--worktree <dir> --prompt-file <file> [--meta-file <file>] [--timeout <s>=1800]` | CLI unchanged. A run now reads `<toplevel of --worktree>/.tarnished/review-agy.json` (`AGY_REVIEW_CONFIG`). `--probe` does not read it |
| `review-agy.sh :: resolve_review_config` | `resolve_review_config <worktree>` → 0 (sets `REVIEW_MODEL`, `REVIEW_EFFORT`, `CONFIG_STATE` ∈ `absent\|unreadable\|valid`), 1 (sets `CONFIG_REASON`; caller fails with `CONFIG_INVALID`, exit 4) | Validation in the order below |
| `review-agy.sh` `agy` invocation | `timeout --kill-after=30 <s> agy --input-format stream-json --output-format stream-json --disable-slash-commands --settings '<json>' [--model <M>] [--effort <E>]` | `--model` / `--effort` are present exactly when the configuration sets them. Never `-p`, `--mode` or `--dangerously-skip-permissions` |
| `review-agy.sh` success predicate | + `init.model == REVIEW_MODEL` when `REVIEW_MODEL` is set | Checked after `permission_mode`. A mismatch or missing field is `MODEL_MISMATCH`, exit 4 |
| `agents.sh :: AGENT_DEFINITIONS` (and both `refresh-assets.sh` copies) | `agy\|Antigravity CLI\|agy\|optional\|true\|.agents/mcp_config.json,.tarnished/review-agy.json` | New destination; derived row `templates/agy/.tarnished/review-agy.json → .tarnished/review-agy.json` |
| `templates/agy/plugin.sh :: plugin_copy` | + `mkdir -p "$t/.tarnished"; copy_with_confirm "${PLUGIN_DIR}/.tarnished/review-agy.json" "$t/.tarnished/review-agy.json"` | Scaffold install |
| `common.sh :: MANIFEST_EXCLUDE_GLOBS` | + `".tarnished/review-agy.json"` | Exact-file form, agent-destination group |
| `verify-mirrors.sh` | + `check_pair "agy: .tarnished/review-agy.json" ".tarnished/review-agy.json" "templates/agy/.tarnished/review-agy.json"` | Workspace mirror |
| `refresh-legacy.json :: helper_hashes` | + `{"commit": "29428068a75e32be6738376d9ba369086b79f42d", "sha256": "sha256:2b1d7f101fb740485bc0619f810c8931c170925241f629a30dbca149a7b73fc6"}` | The #336 updater; fixture `tests/fixtures/refresh-assets.pre-339.sh` |
| `.codex/config.toml` (≡ template) | `model = "gpt-6.3-astra"`, `model_reasoning_effort = "high"` | Codex session and review default |

## Input/Output Schemas

### Input: `.tarnished/review-agy.json` (`AgyReviewConfig`)

| Field | Type | Required | Description |
| --- | --- | --- | --- |
| `$comment` | string | No | Ignored guidance text |
| `model` | string \| null | No | `agy` model id. `\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z`. Null or absent = unset (nothing passed; label `<saved label> (configured)` or `default`) |
| `effort` | string \| null | No | `none` \| `low` \| `medium` \| `high` \| `xhigh` \| `max`. Null or absent = unset (nothing passed; label `inherited`) |

Whole-file rules:

- a regular, non-symlink file whose parent `.tarnished` is not a symlink;
- readable (unreadable → defaults with a warning);
- at most 4096 bytes;
- exactly one JSON value, which is an object with no other keys;
- consistency: when `effort` is set and the last `-` segment of `model` is an effort value, they must be equal.

Shipped value: `{"$comment": "…", "model": "gemini-4-neon-high", "effort": "high"}`.

Validation order (first failure wins):

| # | Check | Outcome on failure |
| --- | --- | --- |
| 1 | Path present (`-e` or `-L`) | `absent` → defaults |
| 2 | `.tarnished` not a symlink; file not a symlink | invalid |
| 3 | Regular file | invalid |
| 4 | Readable | `unreadable` → defaults + warning |
| 5 | Size ≤ 4096 bytes | invalid |
| 6 | `jq -s`: one object; allowed keys; `$comment` string; `model` pattern (`\A…\z` anchors, because jq's `$` also matches before a final newline); `effort` enum | invalid |
| 7 | Bash re-check of both values (`[[ =~ ]]`, enum) | invalid |
| 8 | Consistency rule | invalid |

### Output: meta file (`AgyReviewMeta`, `--meta-file`)

| Field | Type | Description |
| --- | --- | --- |
| `reviewer` | `"agy"` | unchanged |
| `auth` | `account` \| `api-key` \| `""` | unchanged |
| `model` | string | The requested model id; else `<saved label> (configured)`; else `default` |
| `effort` | string | The requested effort; else `inherited` |
| `config` | `absent` \| `unreadable` \| `valid` \| `invalid` \| `""` | **new.** `""` when the run stopped before the configuration was read (probe-stage `UNAVAILABLE`) |
| `model_confirmed` | boolean | **new.** `true` only for `SUCCESS` with a requested model whose `init.model` matched |
| `status` | `SUCCESS` \| `<agy status>` \| `ERROR` \| `TIMEOUT` \| `NO_RESULT` \| `WORKTREE_CHANGED` \| `UNAVAILABLE` \| **`CONFIG_INVALID`** \| **`MODEL_MISMATCH`** | Two new values |
| `conversation_id` | string | unchanged |
| `worktree_unchanged` | boolean | unchanged |

The artifact label is `Antigravity CLI (model: <model>, reasoning effort: <effort>)`. With the shipped file: `Antigravity CLI (model: gemini-4-neon-high, reasoning effort: high)`. Without it: `Antigravity CLI (model: <label> (configured) | default, reasoning effort: inherited)`, unchanged.

## Error Handling

| Error | Code/Type | Description |
| --- | --- | --- |
| Configuration invalid | exit 4, `CONFIG_INVALID`, `config: invalid` | `agy` is not started. Stderr: `the Antigravity CLI review run failed: invalid review configuration <path>: <rule>`. Values are never echoed |
| Configuration unreadable | stderr warning, run continues, `config: unreadable` | Treated as absent (FR-3) |
| Model or effort rejected by `agy` | exit 4, `status` from the result (`ERROR`), `config: valid` | Existing "expected exactly one init event, got 0" plus `(requested --model <M> --effort <E> from .tarnished/review-agy.json; check agy models)`, then the `error` field and stderr tail |
| `init.model` ≠ requested | exit 4, `MODEL_MISMATCH` | `init model is '<x>', not the requested '<M>'` |
| Any other failure | unchanged 2/3/4/5 | #336 contract |
