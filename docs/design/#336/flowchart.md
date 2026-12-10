# Flowchart: #336 Add Antigravity CLI (agy) flavor as primary agent and external reviewer

## Reviewer runner: probe, run and success decision (`review-agy.sh`)

```mermaid
flowchart TD
    A([review-agy.sh]) --> B{"agy on PATH or ~/.local/bin/agy?"}
    B -- no --> U3[["exit 3: not installed + install hint"]]
    B -- yes --> C{"jq, git, timeout present?"}
    C -- no --> U3b[["exit 3: missing tool"]]
    C -- yes --> D["timeout 20 agy models"]
    D --> E{"exit 0, stdout non-empty, no 'sign in' text?"}
    E -- yes --> F["auth = account"]
    E -- no --> G{"GEMINI_API_KEY non-empty?"}
    G -- yes --> H["auth = api-key (modelProvider gemini per run)"]
    G -- no --> U3c[["exit 3: not signed in + sign-in hint"]]
    F --> P{"--probe?"}
    H --> P
    P -- yes --> OK0[["exit 0: auth=..."]]
    P -- no --> S["Build session settings: user's saved rules + deny write_file, command, mcp, read_url, execute_url"]
    S --> FP1["Fingerprint F1"]
    FP1 --> N["One NDJSON user line from the prompt file (jq --rawfile)"]
    N --> R["timeout agy --input-format stream-json --output-format stream-json --disable-slash-commands --settings ..."]
    R --> FP2["Fingerprint F2"]
    FP2 --> W{"F2 == F1?"}
    W -- no --> X5[["exit 5: worktree changed - failed review"]]
    W -- yes --> Q{"agy exit 0 and exactly one result event?"}
    Q -- no --> X4[["exit 4: failed review"]]
    Q -- yes --> V{"status SUCCESS, response non-empty, verdict line present?"}
    V -- no --> X4
    V -- yes --> OK[["exit 0: print response, write meta"]]
```

## `/review` handling of the `agy` row

The ladder and its rules are shared by every row and unchanged. The agy row contributes its availability check (the probe) and its definition of a failed run (runner exit 4 or 5).

```mermaid
flowchart TD
    A([Reviewer resolution: shared ladder]) --> B{"Row being considered is agy"}
    B --> C["Availability check = review-agy.sh --probe"]
    C -- "exit 3" --> D{"Selected by explicit flag?"}
    D -- yes --> STOP[["Stop with the row's install or sign-in hint (shared rule)"]]
    D -- no --> NEXT[["Row unavailable: the ladder falls through (shared rule)"]]
    C -- "exit 0" --> RUN["Phase 3D: review-agy.sh run"]
    RUN -- "exit 0" --> SAVE[["Save artifact with label Antigravity CLI (model ..., reasoning effort default)"]]
    RUN -- "exit 4 or 5" --> FAIL["Failed external run, never saved as a review (exit 5 also lists changed paths)"]
    FAIL --> OFFER[["Show error output, then offer the Claude-native or fresh-context fallback (shared rule)"]]
```

## `setup_agy` (post-create)

```mermaid
flowchart TD
    A([setup_agy]) --> B{"~/.local/bin/agy executable or agy on PATH?"}
    B -- yes --> G1["already installed"] --> GUIDE
    B -- no --> C{"curl or wget?"}
    C -- no --> W1["WARN + manual hint"] --> R0
    C -- yes --> D["Download AGY_INSTALLER_URL to mktemp"]
    D -- fail --> W2["WARN + manual hint"] --> R0
    D -- ok --> E["timeout 600 bash installer"]
    E -- "nonzero or 124" --> W3["WARN + manual hint"] --> R0
    E -- "0" --> F{"~/.local/bin/agy executable?"}
    F -- no --> W4["WARN + manual hint"] --> R0
    F -- yes --> G2["installed"] --> GUIDE["Print sign-in guidance (Google sign-in or GEMINI_API_KEY + modelProvider), rebuild note, PATH note"]
    GUIDE --> R0([return 0])
```
