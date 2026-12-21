# Flowchart: #339 Rebind external reviewers: Codex to gpt-6.3-astra (high), agy to repository-configured Gemini Neon (high)

The `review-agy.sh` run path with configuration resolution. Steps that did not change are collapsed into single boxes. The full #336 predicate is in [../#336/flowchart.md](../#336/flowchart.md).

```mermaid
graph TD
    A[run: --worktree W --prompt-file P] --> B[validate args, tools, W toplevel, meta file]
    B --> C{probe: installed and signed in or API key?}
    C -->|no| X3[exit 3 UNAVAILABLE<br/>configuration not read]
    C -->|yes| D{W/.tarnished/review-agy.json present?}
    D -->|no| DA[config=absent<br/>no --model / --effort<br/>model label: saved label configured or default<br/>effort label: inherited]
    D -->|yes| E{.tarnished or file a symlink,<br/>or not a regular file?}
    E -->|yes| X4C[exit 4 CONFIG_INVALID<br/>agy never started]
    E -->|no| F{readable?}
    F -->|no| DU[config=unreadable + warning<br/>same as absent]
    F -->|yes| G{size <= 4096, one JSON object,<br/>keys within $comment/model/effort,<br/>model plain token, effort in enum?<br/>jq with \A..\z anchors, then bash re-check}
    G -->|no| X4C
    G -->|yes| H{effort set and model ends in<br/>a different effort level?}
    H -->|yes| X4C
    H -->|no| DV[config=valid<br/>--model M if set, --effort E if set<br/>labels: M or fallback, E or inherited]
    DA --> R
    DU --> R
    DV --> R
    R[settings, fingerprint F1, marker<br/>agy ... --settings S plus model args] --> S{change scan + F2 clean?}
    S -->|no| X5[exit 5 WORKTREE_CHANGED]
    S -->|yes| T{timeout, one result,<br/>one init with request-review?}
    T -->|no init, M or E requested| X4R[exit 4: agy rejected the selection<br/>hint names .tarnished/review-agy.json]
    T -->|other failure| X4[exit 4 as before]
    T -->|yes| U{M requested?}
    U -->|no| V
    U -->|yes| W2{init.model == M?}
    W2 -->|no| X4M[exit 4 MODEL_MISMATCH]
    W2 -->|yes| V{exit 0, SUCCESS,<br/>non-empty response, verdict line?}
    V -->|no| X4
    V -->|yes| Y[write meta: model, effort, config,<br/>model_confirmed = M requested<br/>final change scan, print response, exit 0]
```
