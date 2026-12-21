# Antigravity CLI execution

Read this together with `execution.md` in the same directory when your agent id is `agy`. It holds the Antigravity-specific part of lifecycle execution; the shared rules stay in `execution.md`.

## Tool translation

Translate Claude tool names to Antigravity capabilities: Read/Glob/Grep to file reads and code search, Edit/Write to the file edit and write tools, Bash to `run_command`, and Agent to `invoke_subagent`. Dispatch the built-in `self` subagent for an author or reviewer role and `research` for read-only exploration. A subagent starts without the parent's conversation history and inherits the workspace, so pass it everything it needs in the dispatch prompt.

## Session defaults and roles

The interactive session model and reasoning effort are your own `agy` settings (`/model`, `/effort`); Tarnished does not change them. The external-review model and effort are the one repository-level `agy` setting: `.tarnished/review-agy.json`, which `.claude/scripts/review-agy.sh` passes to review runs only. Never pass a Claude or Codex model ID to `agy`. `designer` and `executor` subagents inherit the session model.

## Skill invocation

The lifecycle skills under `.agents/skills/` are Antigravity workspace skills and become slash commands in the interactive session:

- `/issue` - create a GitHub Issue from requirements.
- `/design <issue_number>` - create/reuse the issue branch and write design artifacts.
- `/implement <issue_number>` - implement, build, test, and commit.
- `/review` - request or perform independent review and save `docs/review/#{issue_number}/review.md`.
- `/pr [target_branch] [--merge]` - create the PR, validate CI, optionally merge, and update the target branch.
- `/flow [--issue N] [--base <branch>] [--from <stage>] [--merge]` - run the stages above end to end for one issue, entering at the first incomplete stage.

Treat user prompts such as `issue`, `design`, `implement`, `review`, `pr`, `flow`, and natural-language mentions of Codex-style `$issue` … `$flow` as aliases for the matching skill. If a skill is not visible in the current session, run `/skills reload`, or read `.agents/skills/<name>/SKILL.md` directly and follow it. The `Ready for /<skill> …` lines in the skills' output use this syntax.

## erd commands

`agy` has no Claude slash commands. Read an erd command from `.tarnished/workflows/erd.local/<command>.md` when that overlay exists, else from `.tarnished/workflows/erd/<command>.md`, and follow it.

## Review

As an external reviewer, `agy` is run by `.claude/scripts/review-agy.sh`, which passes the review policy for that run only and reports a run as failed unless it is proven successful and nothing changed inside the reviewed worktree or its git directories. The runner detects any change inside the reviewed worktree and its git directories; effects outside them (other paths, network) are prevented only by `agy`'s own permission rules, which are unverified (checklist M7 in `docs/setup.md`). When `agy` drives `/review` itself, it never runs `agy` as its own reviewer: use another installed external reviewer, else a fresh-context `invoke_subagent` reviewer.

## Permissions

For Claude Code `--dangerously-skip-permissions` parity in externally sandboxed devcontainers, start Antigravity explicitly with:

```bash
agy --dangerously-skip-permissions
```

Do not make this the project default; it approves every tool call.
