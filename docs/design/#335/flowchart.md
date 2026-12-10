# Flowchart: #335 Generalize agent selection: independent primary/reviewer and vendor-neutral .agents assets

## 1. `agent_selection_resolve` — CLI / prompt inputs to a selection

Inputs: `--primary P?`, `--reviewer R?`, `--ai-profile A?`, install flags `I[]` (`--<optional id>`). Output: selection JSON (design §Type Definitions) or exit 1.

```mermaid
graph TD
    S[Inputs P?, R?, A?, I] --> V1{P given and P not a known id?}
    V1 -->|yes| E1["exit 1: Unknown agent for --primary, list ids"]
    V1 -->|no| V2{R given and R not a known id and R != none?}
    V2 -->|yes| E2["exit 1: Unknown agent for --reviewer, list ids + none"]
    V2 -->|no| INS[installed = always agents + I + P? + R? unless none]
    INS --> A0{A given?}

    A0 -->|dual| D1{P or R given?}
    D1 -->|yes| E3["exit 1: dual cannot be combined with --primary/--reviewer"]
    D1 -->|no| DUAL[primary=claude, review=none, installed += codex, dual=true,<br/>displays: Claude Code + Codex CLI / Cross-agent review]

    A0 -->|claude-main| LP1[implied primary = claude]
    A0 -->|codex-main| LP2[implied primary = codex, installed += codex]
    LP1 --> LR[implied reviewer = default reviewer of implied primary over installed]
    LP2 --> LR
    LR --> C1{P given and P != implied primary,<br/>or R given and R != implied reviewer?}
    C1 -->|yes| E4["exit 1: --ai-profile implies primary/reviewer, make them agree"]
    C1 -->|no| SEL[primary, review = implied values]

    A0 -->|not given| N1[primary = P or claude]
    N1 --> N2[review = R or default reviewer]
    N2 --> SEL

    SEL --> SAME{review != none and review == primary?}
    SAME -->|yes| E5["exit 1: --primary and --reviewer name the same agent"]
    SAME -->|no| PROJ[Legacy projections:<br/>ai_profile = codex-main if primary==codex else claude-main<br/>codex_enabled = codex in installed<br/>displays from definition, none -> Manual review]
    DUAL --> PROJ2[ai_profile = dual, codex_enabled = true]
    PROJ --> OUT[selection JSON]
    PROJ2 --> OUT
```

**Default reviewer** (used when no reviewer is fixed): the first agent in definition order that is in `installed` and is not the primary, else `none`. With today's definition order (`claude`, `codex`): primary `claude` → `codex` if installed, else `none`; primary `codex` → `claude`.

## 2. Selection source for maintenance (`populate_setup_state_from_manifest`, `stage_render_placeholders`, `infer_scaffold_options`)

`agent_selection_from_options` reads the identifier keys together with `ai_profile` from the same object. When the identifier keys are present, rendered, valid and consistent with `ai_profile`, they give `primary`, `review` and `installed`, and `ai_profile == "dual"` additionally restores the dual selection. When they are absent or unrendered, the legacy keys are used. When they are present but invalid or inconsistent, it returns 1.

```mermaid
graph TD
    M[scaffold_options] --> M1{any identifier key present?}
    M1 -->|yes| MV{all three present, valid,<br/>consistent with ai_profile of the same object?}
    MV -->|no| ERR["manifest_read rejects: Invalid manifest scaffold options"]
    MV -->|yes| OPT1[agent_selection_from_options manifest]
    M1 -->|no| P0{target profile has rendered identifier keys?}
    P0 -->|no| L
    P0 -->|yes| PV{all three valid and<br/>consistent with the profile's ai_profile?}
    PV -->|no| W["warn: identifier keys invalid or inconsistent, using legacy fields"] --> L
    PV -->|yes| OPT2[agent_selection_from_options profile]
    OPT1 --> D{ai_profile of that object == dual?}
    OPT2 --> D
    D -->|yes| DUALSEL["ids primary/review/installed + dual=true,<br/>ai_profile=dual, Claude Code + Codex CLI / Cross-agent review"]
    D -->|no| IDSEL["ids primary/review/installed,<br/>ai_profile = projection of ids, displays from definition"]
    L["agent_selection_from_legacy<br/>ai_profile from manifest, else profile, else claude-main<br/>codex_enabled from manifest, else .codex/config.toml exists"]
    DUALSEL --> APPLY[apply_agent_selection]
    IDSEL --> APPLY
    L --> APPLY
```

Consistency (checked in `MV` and `PV` by the same function): `dual` ⇒ primary `claude`, reviewer `none`, `codex` ∈ installed; `codex-main` ⇒ primary `codex`; `claude-main` ⇒ primary ≠ `codex`; `ai_profile` absent ⇒ no constraint. Rows 3 and 6 carry equal ids and are told apart only at `D`. A profile with `dual` and non-row-6 ids goes to `W` → `L`, which yields dual from the legacy key.

## 3. `refresh-assets.sh` row gating (replaces `codex_selected`)

```mermaid
graph TD
    R[catalog row dst] --> G1{dst equals or is under a destination<br/>owned by agent X in the agent table?}
    G1 -->|yes| AE{agent_enabled X?}
    AE -->|no| SKIP[skip row]
    AE -->|yes| RECON[reconcile_mapping row]
    G1 -->|no| G2{dst equals or is under a SHARED_AGENT_DESTINATIONS entry?}
    G2 -->|no| RECON
    G2 -->|yes| SE{shared_assets_enabled?<br/>any enabled reads_shared agent, or .agents/skills exists}
    SE -->|no| SKIP
    SE -->|yes| RECON
```

`agent_enabled X` is true when any of the following holds (a union, never subtraction):

1. X is `always`.
2. The profile's `installed_agents` / `primary_agent_id` / `review_agent_id` names X.
3. The manifest `scaffold_options` names X in the same keys.
4. One of X's destinations exists in the project.
5. X is `codex` and a frozen legacy rule holds: `ai_profile` ∈ {codex-main, dual}; `codex_enabled == true`; `.agents/skills` exists while the profile is absent or has no identifier keys.

## 4. `/review` reviewer resolution

```mermaid
graph TD
    F{reviewer flag given?} -->|yes| FR[row declaring the flag]
    FR --> FA{external row available?}
    FA -->|no| STOP[stop with the row's unavailable hint]
    FA -->|yes| RUN[run the row's invocation]
    F -->|no| C["configured reviewer id:<br/>roles.external-reviewer.agent -> review_agent_id -> legacy display table"]
    C --> PR["primary by the role rule:<br/>dual -> active session agent, else primary_agent_id, else legacy display"]
    PR --> C1{id has a row, id != primary, available in this session?}
    C1 -->|yes| RUN
    C1 -->|no / none| X[first external row in table order,<br/>id != active session agent, availability passes]
    X -->|found| RUN
    X -->|none| S{Claude Code session?}
    S -->|yes| NAT[native row: code-reviewer subagent, marked fallback]
    S -->|no| FC[fresh-context read-only subagent,<br/>else inline review labelled self-review]
    RUN --> MOD[model/effort from the row's source, artifact label from the row]
    NAT --> MOD
```

New-shape dual profile (`review_agent_id: none`): a Claude session gets rung 2 none, then `X` = codex (if installed), else `NAT`. A Codex session gets rung 2 none, then `X` skips codex (self), then `FC`. Both match pre-#335 behavior.
