# Codex CLI execution

Read this together with `execution.md` in the same directory when your agent id is `codex`. It holds the Codex-specific part of lifecycle execution; the shared rules stay in `execution.md`.

## Tool translation

Translate Claude tool names to Codex capabilities: Read/Glob/Grep to file reads and `rg`, Edit/Write to patch tools, Bash to shell execution, and Agent to collaboration tools.

## Session defaults and roles

The Codex session default model and reasoning effort live in `.codex/config.toml`. For Codex-native `designer` and `executor` tasks, inherit the active Codex model and reasoning effort unless a supported explicit `roles.<role>.model` override is configured. Never send a Claude model ID to Codex.

## Skill invocation

The lifecycle skills under `.agents/skills/` are Codex repo-local skills:

- `$issue` - create a GitHub Issue from requirements.
- `$design <issue_number>` - create/reuse the issue branch and write design artifacts.
- `$implement <issue_number>` - implement, build, test, and commit.
- `$review` - request or perform independent review and save `docs/review/#{issue_number}/review.md`.
- `$pr [target_branch] [--merge]` - create the PR, validate CI, optionally merge, and update the target branch.
- `$flow [--issue N] [--base <branch>] [--from <stage>] [--merge]` - run the stages above end to end for one issue, entering at the first incomplete stage.

Treat user prompts such as `issue`, `design`, `implement`, `review`, `pr`, `flow`, and natural-language mentions of Claude-style `/issue`, `/design`, `/implement`, `/review`, `/pr`, and `/flow` as aliases for the matching Codex skill. If the skill is not visible in the current Codex session, read `.agents/skills/<name>/SKILL.md` directly and follow it. Codex's slash-command namespace remains reserved for Codex built-ins; `$issue` style invocation is the native skill path. The `Ready for $<skill> …` lines in the skills' output use this syntax.

## Sandbox bypass

For Claude Code `--dangerously-skip-permissions` parity in externally sandboxed devcontainers, start Codex explicitly with:

```bash
codex --dangerously-bypass-approvals-and-sandbox
```

Do not make this the project default; it disables approval prompts and sandboxing.
