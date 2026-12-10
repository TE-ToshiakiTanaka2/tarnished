# Shared Agent Workflows

This directory holds the project’s agent-neutral lifecycle contracts.

## Source-of-truth graph

The lifecycle is expressed at three altitude levels. Each level has a distinct job — they are projections of one another, not competing sources:

| Level | Location | Role |
| --- | --- | --- |
| **Contract** | `.tarnished/workflows/{issue,design,implement,review,pr,flow}.md` | Agent-neutral inputs/procedure/outputs per stage. Tool-specific entrypoints must preserve these semantics. |
| **Operational spec** | `.claude/skills/*/SKILL.md` | The detailed, executable procedure (phases, branch/commit/PR contracts, artifact destinations, reporting contracts). This is where behavior is authored. |
| **.agents projection** | `.agents/skills/*/SKILL.md` | Thin pointers that read the contract and the operational spec, translating Claude-specific tool references for every agent that loads `.agents/skills` (per-agent details in `flow/references/execution-<id>.md`). |

Detailed sub-step behavior lives in the erd command docs. `.claude/commands/erd/*` is the authored copy; `.tarnished/workflows/erd/*` is a byte-identical projection for agents that cannot execute Claude slash commands (generated at scaffold time and kept current by `refresh-assets.sh` for projects using the current default catalog or explicit equivalent mappings; existing projects can migrate safely with the current checkout’s `setup.sh --refresh`).

When editing any level, keep the others aligned in the same commit. Upstream tarnished enforces byte-identity of its own mirrored template trees in CI; a scaffolded project carries no equivalent check, so alignment here is the author's responsibility.

## Agent Profile

Read the current profile, primary agent, review agent and role overrides from `.tarnished/agent-profile.json`. That project-owned configuration is authoritative; these centrally refreshed contracts do not embed scaffold-time selections.

## Which role you hold

Every agent reading these contracts works out its own role from the profile with the rule below. It is carried verbatim, between the same markers, by `.agents/skills/flow/references/execution.md` and the root `AGENTS.md`.

<!-- role-rule:start -->
**Which role you hold.** Your agent id is the name of your CLI command (`claude`, `codex`, …). Read `.tarnished/agent-profile.json`, then apply the first rule that matches:

1. `ai_profile` is `dual`: you are the primary agent, whichever installed agent you are. The session the user is driving runs the lifecycle, and its review comes from a different agent or a fresh context. Check this before the identifier keys.
2. `primary_agent_id` is present and rendered: you are the primary agent if it equals your id. You are the configured review agent if `review_agent_id` equals your id.
3. Otherwise, for a profile written before identifier keys existed, map `primary_agent` and `review_agent` through the legacy table, then apply rule 2 to the result. The legacy table maps `Claude Code` to `claude` and `Codex CLI` to `codex`. `Claude Code + Codex CLI` means rule 1. `Manual review` and `Cross-agent review` mean no configured review agent.
4. Otherwise (the profile is absent or unreadable, or its values are still unrendered `{{…}}` placeholders), the binding is unknown. Act as the primary agent for what the user asks.

The primary agent drives the full lifecycle. Every other agent, whether the configured review agent or an installed agent without a role, focuses on independent review. It does not take over implementation unless the primary agent or the user explicitly asks it to apply fixes. In every case the user's requested scope comes first.
<!-- role-rule:end -->

## Roles

Workflows name roles, never models, so a project can retarget models without editing workflow or skill files.

| Role | Execution | Responsibility |
| --- | --- | --- |
| `orchestrator` | Inline — it **is** the main session | Requirements dialogue, issue authoring, review of every delegated artifact, review triage, merge decision, escalation to the user |
| `designer` | Delegated subagent | Design artifacts, once the specification is settled |
| `executor` | Delegated subagent | Implementation, review-fix application, PR authoring and CI monitoring |
| `external-reviewer` | Separate vendor CLI or a fresh context | Independent review of the branch diff |

Role bindings live in `.tarnished/agent-profile.json` under `roles`, which is the single authoritative place. When that key is absent — a project scaffolded before it shipped — every role binds to the primary agent and `external-reviewer` binds to the review agent.

Each stage's **authoring** has one owner and the orchestrator reviews rather than co-authors; a delegated subagent routes its own internal work. This replaces the earlier rule that routed work by nature *within* a stage.

| Stage | Writes | Reviews |
| --- | --- | --- |
| `issue` | `orchestrator` | the user, through the requirements dialogue |
| `design` | `designer` | `orchestrator`, against the issue's Requirements |
| `implement` | `executor` | `orchestrator`, against the design |
| `review` | `external-reviewer` | `orchestrator` triages; `executor` applies the fixes |
| `pr` | `executor` drafts the body and monitors CI; `orchestrator` creates the PR | `orchestrator` checks the content and owns the merge decision |

The orchestrator handles user decisions. `designer` and `executor` resolve routine choices within accepted requirements using repository evidence. A missing decision that changes scope, public behavior, design intent, or authority returns a **blocked-result** with the question, options, checked evidence, and completed independent work.

Delegation requires a primary agent that can run subagents. Where it cannot, every stage runs inline under the primary agent and the report says so; the procedure is unchanged, and what is lost is the model separation between roles.

The routing table, the model binding per role, and the blocked-result contract are specified in `.claude/skills/_shared/delegation/SKILL.md`. Where this contract and the skills disagree, the skills are authoritative: Claude assets, applicable `.agents` skills and these contracts share the refresh distribution. Older catalogs and preserved conflicts can still leave a contract stale.

## Lifecycle

1. `issue` - discover requirements, estimate scope, and create a GitHub Issue.
2. `design` - create or update design artifacts before implementation.
3. `implement` - implement the issue in focused commits.
4. `review` - obtain an independent review of the branch (configured review agent, external review CLI, or a fresh-context fallback review).
5. `pr` - clean up, create a pull request, validate CI, and optionally merge.

`flow` runs these stages end to end for one issue, entering at the first incomplete stage. It is an orchestration entrypoint over the five stages, not a sixth stage.

## Shared Artifacts

- `docs/design/shared/` stores cumulative project truth.
- `docs/design/#{issue_number}/` stores per-issue design deltas.
- `docs/review/#{issue_number}/review.md` stores independent review output and applied-fix summaries.
