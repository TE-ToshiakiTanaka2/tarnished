# Lifecycle execution

Read this reference for any Tarnished lifecycle skill. It adapts the shared procedures to every agent that loads `.agents/skills`; artifact destinations, review criteria, and stage ownership remain defined by the shared workflows.

Identify yourself by your CLI command name, which is your agent id (`codex`, …). When `execution-<id>.md` exists in this directory, read it as well: it carries your agent's concrete tool translation, session defaults and invocation syntax.

## Scope and continuity

Apply system and developer instructions first, then the user's request and existing authorization, then repository and skill guidance. A procedural example does not create an approval gate. Complete authorized preparation before asking about a remaining action. Merge requires `--merge` or an explicit merge request; an end-to-end flow does not imply deployment or unrelated messages.

Use conversation and repository evidence before asking for inputs. Make routine reversible implementation choices within the accepted requirements and record consequential assumptions. Ask for decisions that change scope, public behavior, or authority; continue independent work while an answer is pending. A status question or correction steers the active task. On resumption, inspect existing artifacts and preserve completed stages.

If an instruction leaves work blocked, link and quote its exact source and state what decision or capability is missing. Missing optional MCP tools use built-in search and file reads. Missing required inputs follow the stage's prerequisite contract.

## Tools and roles

Translate Claude tool names to your agent's own capabilities: Read/Glob/Grep to file reads and search, Edit/Write to file edits, Bash to shell execution, and Agent to subagent or collaboration tools. For erd instructions, read `.tarnished/workflows/erd.local/<command>.md` when present, otherwise `.tarnished/workflows/erd/<command>.md`, instead of trying to execute Claude slash commands. Load references for the active stage only.

<!-- role-rule:start -->
**Which role you hold.** Your agent id is the name of your CLI command (`claude`, `codex`, …). Read `.tarnished/agent-profile.json`, then apply the first rule that matches:

1. `ai_profile` is `dual`: you are the primary agent, whichever installed agent you are. The session the user is driving runs the lifecycle, and its review comes from a different agent or a fresh context. Check this before the identifier keys.
2. `primary_agent_id` is present and rendered: you are the primary agent if it equals your id. You are the configured review agent if `review_agent_id` equals your id.
3. Otherwise, for a profile written before identifier keys existed, map `primary_agent` and `review_agent` through the legacy table, then apply rule 2 to the result. The legacy table maps `Claude Code` to `claude` and `Codex CLI` to `codex`. `Claude Code + Codex CLI` means rule 1. `Manual review` and `Cross-agent review` mean no configured review agent.
4. Otherwise (the profile is absent or unreadable, or its values are still unrendered `{{…}}` placeholders), the binding is unknown. Act as the primary agent for what the user asks.

The primary agent drives the full lifecycle. Every other agent, whether the configured review agent or an installed agent without a role, focuses on independent review. It does not take over implementation unless the primary agent or the user explicitly asks it to apply fixes. In every case the user's requested scope comes first.
<!-- role-rule:end -->

Resolve role overrides from `.tarnished/agent-profile.json` using the shared delegation contract. Claude frontmatter model IDs apply only to Claude dispatch. A non-null model override belongs to the vendor of the actual dispatcher, including in `dual` mode; keep shared overrides `null` to inherit each vendor's defaults. Never silently substitute an unsupported configured model. The external reviewer takes its model and effort from the configuration file named in its `/review` reviewer-table row (Codex: `.codex/config.toml`; Antigravity CLI: `.tarnished/review-agy.json`, read by the runner); record actual runtime settings when available, and label unverified settings as configured rather than resolved.

When delegation is available and permitted, give the stage author its issue requirements, relevant artifacts, accepted user decisions, base branch, owned paths, allowed writes/commits, and completion criteria. Use the role responsibilities in `.claude/agents/{designer,executor,code-reviewer}.md` when present, translating their tools as above. Keep one author per stage; parallel work needs disjoint ownership. The orchestrator can inspect requirements and prepare validation while the author works, then review the returned changes before advancing. A subagent receives only the authority already granted to its parent.

Independent review uses a fresh context with raw requirements, design, and diff, without the author's reasoning or preferred verdict. If no independent reviewer can run, label inline review as self-review and disclose the missing independence. If delegation is unavailable or prohibited, perform the stage inline and report the limitation; do not infer capability from the agent family.

## Verification and handoff

Choose checks from the changed behavior and repository requirements. Reuse successful checks for unchanged code, and rerun affected checks after fixes. Do not add tests that only assert prompt wording or repeat broad suites without a new failure, change, or unresolved risk. Template edits require mirror verification; executable changes need relevant behavioral checks. Report skipped or unavailable required checks explicitly.

Keep the user's language and lead with the outcome. Report artifacts, actual verification, and material limitations. Retain mandated review output and saved metadata without repeating the entire workflow in chat.
