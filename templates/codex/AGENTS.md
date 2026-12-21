# {{PROJECT_NAME}} - Agent Guide

This project uses Tarnished's shared agent workflow layer. Every agent that reads this file follows the same lifecycle and artifact contracts as Claude Code, even when invocation syntax differs.

## Agent Profile

- **Profile**: `{{AI_PROFILE}}`
- **Primary agent**: `{{AI_PRIMARY_AGENT}}`
- **Review agent**: `{{AI_REVIEW_AGENT}}`
- **Shared workflow source**: `.tarnished/workflows/`

## Operating Mode

Follow the user's requested scope. An ordinary edit or explanation does not require the full issue lifecycle. A review-only request produces findings without applying fixes; implement changes when requested.

Read `.agents/skills/flow/references/execution.md` when using lifecycle skills, plus your agent's `execution-<id>.md` beside it when present. Preserve prior authorization, make routine choices from repository evidence, and complete the requested work. Ask only when a missing decision materially changes the result or needs new authority. If a skill requires a pause, link and quote the instruction and explain the blocker. Keep progress and final reports concise while retaining the required artifact fields.

<!-- role-rule:start -->
**Which role you hold.** Your agent id is the name of your CLI command (`claude`, `codex`, …). Read `.tarnished/agent-profile.json`, then apply the first rule that matches:

1. `ai_profile` is `dual`: you are the primary agent, whichever installed agent you are. The session the user is driving runs the lifecycle, and its review comes from a different agent or a fresh context. Check this before the identifier keys.
2. `primary_agent_id` is present and rendered: you are the primary agent if it equals your id. You are the configured review agent if `review_agent_id` equals your id.
3. Otherwise, for a profile written before identifier keys existed, map `primary_agent` and `review_agent` through the legacy table, then apply rule 2 to the result. The legacy table maps `Claude Code` to `claude` and `Codex CLI` to `codex`. `Claude Code + Codex CLI` means rule 1. `Manual review` and `Cross-agent review` mean no configured review agent.
4. Otherwise (the profile is absent or unreadable, or its values are still unrendered `{{…}}` placeholders), the binding is unknown. Act as the primary agent for what the user asks.

The primary agent drives the full lifecycle. Every other agent, whether the configured review agent or an installed agent without a role, focuses on independent review. It does not take over implementation unless the primary agent or the user explicitly asks it to apply fixes. In every case the user's requested scope comes first.
<!-- role-rule:end -->

The primary agent's lifecycle:

1. `issue` - clarify requirements and create a GitHub Issue.
2. `design` - create design artifacts before implementation.
3. `implement` - implement the issue in focused commits.
4. `review` - request independent review from the configured review agent.
5. `pr` - create the pull request and validate CI.

`flow` runs these five end to end for one issue, entering at the first incomplete stage.

## Shared Workflow Contract

Read `.tarnished/workflows/README.md` first, then follow the workflow file matching the task:

- `.tarnished/workflows/issue.md`
- `.tarnished/workflows/design.md`
- `.tarnished/workflows/implement.md`
- `.tarnished/workflows/review.md`
- `.tarnished/workflows/pr.md`
- `.tarnished/workflows/flow.md` (absent in projects scaffolded before it shipped — proceed on the per-stage contracts)

Detailed `erd:*` behavior is available under `.tarnished/workflows/erd/`. Use those files as readable equivalents of Claude Code's `.claude/commands/erd/*` slash-command docs for agents that cannot execute Claude slash commands.

The lifecycle should feel the same as Claude Code's `/issue`, `/design`, `/implement`, `/review`, and `/pr` skills. Claude-specific `SKILL.md` files and slash commands are projections of the same workflow intent, not a separate source of truth.

## Foundation Maintenance

Tarnished maintains distributed AI skills, workflows and complete `.claude/settings.json` / applicable `.codex/config.toml` / applicable `.agents/mcp_config.json` / applicable `.tarnished/review-agy.json` files. Bare setup reruns and `--refresh` update AI assets; root-inclusive `--upgrade` also updates eligible runtime helpers, while module-only upgrades retain their scope. Currently distributed AI targets are installed even when edited, unknown or previously deleted; differing existing bytes require a verified backup before replacement, and matching bytes need no backup. Custom keys inside distributed settings files are backed up and replaced using the selected distribution values. Preserve application code, scaffold seeds, project-only siblings, profile/model overrides in `.tarnished/agent-profile.json`, native local settings and configured `.local` sidecars. Native local settings are not whole-file replacement overlays. Backups use unique private runs under `.tarnished/backups/`, retain original relative paths, are excluded from refresh/prune ownership and are never automatically deleted. Report restoration paths; failed backups or detected concurrent changes preserve the live file and prior baseline. Only proven unchanged upstream-origin files may be removed after verified upstream disappearance; never infer ownership by walking project files. Use current setup for legacy catalog and installed-updater migration before relying on container-start refresh. Unrecognized installed updaters require explicit review and migration. A root AI update may proceed when helper work is blocked, but the combined upgrade must report helper failures with a nonzero result.

## Lifecycle Skills

Shared lifecycle skills are shipped under `.agents/skills/` (`issue`, `design`, `implement`, `review`, `pr`, `flow`) and are read by every agent that loads `.agents/skills`. How a skill is invoked depends on the agent; the syntax is in your agent's `.agents/skills/flow/references/execution-<id>.md`. If a skill is not visible in the current session, read `.agents/skills/<name>/SKILL.md` directly and follow it.

## Review Responsibilities

The canonical list lives in the "Review Criteria" section of the Review Prompt Template in `.claude/skills/review/SKILL.md`, which is what the `review` workflow sends to its reviewer. It is restated here because an ad-hoc agent session never receives that prompt — this file is the only carrier.

When acting as reviewer, check:

1. **Bugs & Logic Errors**: incorrect behavior, off-by-one, null/undefined issues
2. **Security**: injection, auth issues, secrets exposure, input validation, unsafe shell usage
3. **Performance**: inefficient algorithms, unnecessary allocations, N+1 queries
4. **Code Quality**: readability, naming, DRY violations, overly complex logic
5. **Type Safety**: missing types, unsafe casts, improper use of the type system
6. **Error Handling**: unhandled exceptions, missing edge cases
7. **Test Coverage**: are new or changed behaviors verified? Name the untested paths
8. **Design Adherence**: does the implementation match the design artifacts?
9. **Requirement Adherence**: does the branch carry every requirement in the issue, including requirements omitted from the design?

Report gaps and defects, not stylistic nitpicks. A code-quality finding must materially affect maintainability or violate a documented project rule. Verify claims by reading the code before asserting them.

## Review Output Format

```markdown
## Review Summary

**Overall**: APPROVE / REQUEST_CHANGES / COMMENT

## Critical Issues
- [file:line] Description and suggested fix

## Major Issues
- [file:line] Description and suggested fix

## Minor Issues
- [file:line] Description and suggested fix

## Suggestions
- [file:line] Optional improvements
```

If there are no findings in a category, say so explicitly.

Critical and Major must be fixed before the pull request; Major may be deferred only with a recorded rationale. Minor is fixed when cheap. Suggestions carry no obligation. These four levels are used by every reviewer in the project, so no per-reviewer translation is needed at triage.

## Project Context

- This project uses Devcontainer for development environments.
- Follow conventional commit format for suggested changes.
- Respect existing code patterns and architecture decisions.
- Preserve user-authored files and avoid broad destructive commands.
