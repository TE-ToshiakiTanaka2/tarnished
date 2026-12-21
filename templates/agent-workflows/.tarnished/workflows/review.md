# Workflow: review

Request an independent second opinion on the current branch before PR creation.

## Inputs

- Current feature branch.
- Target branch (default `develop`).
- Merge base with the target branch.
- Commit history and diff.
- Design artifacts for the issue when available.

## Procedure

1. Detect the current branch, target branch, and merge base.
2. Extract the issue number from the branch name when possible.
3. Determine inspection depth from diff size and affected areas; assess all nine criteria even for small changes. Parse reviewer flags separately from the optional target branch.
4. Resolve the reviewer in priority order. The reviewer table in `.claude/skills/review/SKILL.md` lists, per reviewer, its flags, availability check, headless invocation, model and reasoning-effort source, and artifact label; each reviewer is identified by its agent id. Determine roles with the role rule in `.tarnished/workflows/README.md` ("Which role you hold").
   1. An explicit reviewer flag selects its table row; an unavailable external reviewer stops with that row's install or sign-in hint.
   2. The agent bound to the `external-reviewer` role in `.tarnished/agent-profile.json`, defaulting to the profile's review agent (`review_agent_id`; for profiles without identifier keys, the `review_agent` display string mapped through the legacy table; treat absent, unrendered or `none` values as no configured reviewer), when it has a table row, is available in this session, and is distinct from the primary agent (role rule; in `dual`, the active session's agent). Its model and reasoning effort come from the reviewer's configuration file named in its table row, which is their single declaration site.
   3. An installed external review CLI from the table that is not the active session's agent.
   4. A fresh-context independent review by the primary agent itself (e.g. a read-only reviewer subagent), marked as a fallback review.
5. Review for bugs and logic errors, security, performance, code quality, type safety, error handling, test coverage, adherence to the design artifacts, and adherence to the issue's own requirements. The design and the issue are two distinct ground truths: comparing only against the design lets a requirement dropped before the design was written pass every check. The canonical criteria list, worded for a reviewer prompt, is the "Review Criteria" section of the Review Prompt Template in `.claude/skills/review/SKILL.md`; insert it inline when constructing the prompt rather than referring the reviewer to a path.
6. Save the full review output to `docs/review/#{issue_number}/review.md`, recording which reviewer produced it along with the model and reasoning effort it actually resolved to.
7. For review-only requests, report findings without applying fixes. When fixes are requested or review is part of `flow`, classify each finding as Critical, Major, Minor, or Suggestion — triage is the orchestrator's. Fix Critical and Major before the pull request, delegating the application to the `executor`; record a rationale for anything deliberately deferred. Then append verified fix dispositions and completion evidence, using `.claude/skills/review/references/completion.md` when available. Completion must cover the current implementation, fetched target commit, and issue body; a clean review may record `None required` without a fix commit. A report-only review with unresolved required fixes cannot satisfy completion.

## Output

- Review verdict: `APPROVE`, `REQUEST_CHANGES`, or `COMMENT`.
- Saved review artifact, recording reviewer identity, model, and reasoning effort, plus the fix summary.
