# Workflow Guide

How you, Claude Code and Codex work together, from idea to merged PR. `AGENTS.md` holds the
rules. This file explains how to carry them out. `docs/decisions.md` explains why they exist.

## Who does what

| Actor | Does | Does not |
|---|---|---|
| **You** | Set direction, confirm the next step, approve risky actions, review and merge | Write boilerplate |
| **Claude Code** | Plan, design, review, debug, coordinate | Merge |
| **Codex** | Build well-specified tasks on its own | Plan, design, merge |

These are defaults. Either tool can fill any role.

```mermaid
flowchart LR
    A[Idea or bug] --> B{Trivial?}
    B -->|Yes| D[Build it]
    B -->|No| C[Plan, you approve] --> D
    D --> E[Checks pass] --> F[Draft PR] --> G[You review and merge]
```

## Session lifecycle

1. A hook adds `HANDOFF.md` and the active tasks to the session. If the brief is missing, read both files.
2. The agent reports the current state, proposes one next step and waits for you to confirm.
3. At about 50-60% context, the agent updates `HANDOFF.md`. You run `/clear` and start again.

Chat history does not survive `/clear`. Only files do.

## Planning

- **Trivial:** one file, no new abstraction, no behavior change. State "No plan needed: <reason>" and do it.
- **More than about 3 files:** map every touch point and confirm the plan first. Use `docs/plans/planning-template.md`.
- **UI work:** write a design brief first, using `impeccable:shape` or the fallback below.
- **Once approved:** add a row to `docs/AGENT_TASKS.md` and a spec in `docs/tasks/`, before building.

## Worktrees and branches

Every agent that changes files works in its own worktree. Read-only agents do not need one.

```bash
git fetch origin
git worktree add --no-track -b feat/name .claude/worktrees/feat/name origin/HEAD
cd .claude/worktrees/feat/name
```

- `origin/HEAD` missing or outdated? Run `git remote set-head origin -a`.
- No remote yet? Use `HEAD` instead of `origin/HEAD`. The repository needs one commit first.
- Branch names start with `feat/`, `fix/` or `chore/`.
- After you merge: `git worktree remove .claude/worktrees/feat/name`, then `git branch -d feat/name`.
- Trivial changes and docs may go straight to the default branch. `src/` changes never do.

## Delegating a task

`docs/agent-roster.json` names one model per role. Use the orchestrator's model for architecture,
bugs with an unknown cause, security work that does not follow an existing pattern, and every
xhigh security review, familiar pattern or not. The role stays the same.
Never give implementation to the researcher's model unless the spec meets every limit below.

One spec file is one session. It must contain everything the implementer needs:

- Exact files to touch and what changes in each. No "and related files".
- Files that must not be touched.
- Acceptance criteria that a command or a specific observation can check.
- Any research, already summarized. The implementer does not explore.
- One outcome, at most 5 files and about 300 changed lines. Split anything larger.
- No new abstractions. That is architecture work.

After three failed attempts at the same criterion, stop and report what was tried.

The implementer returns a short summary, the files touched and any open questions. The reviewer
gets the spec and the diff, not the conversation. Parallel tasks each get a worktree and a PR.
Codex has no browser, so Claude Code captures UI screenshots during review.

## Checks

Create `.scripts/quality-gates.sh` once you have a stack and make it executable. It runs on every
commit that is not documentation only. Without it, no project tests run at commit time.

```sh
#!/bin/sh
npm run lint && npx tsc --noEmit && npm test
```

| Protection | When | What happens |
|---|---|---|
| `check-branch.sh` | Agent edits a file under `src/` on the default branch | Blocked |
| `guard-destructive.sh` | Agent runs a destructive command, skips commit checks or merges a PR | Claude Code asks you. Codex is blocked, so run it yourself. |
| `pre-commit` | Commit of `src/` on the default branch, or a failing gate | Blocked |
| `commit-msg` | Subject is not `type: description` | Blocked |

These catch mistakes. They are not a sandbox: a script can still delete files. For enforcement on
GitHub, turn on branch protection where your plan allows it.

## Pull requests

Agents open draft PRs with the template in `.github/`. You review and merge. The PR body must show
evidence for the type of change, listed in `AGENTS.md`. For UI changes, embed the before and after
images. For a bug fix, name the test that failed before the fix.

## Without the Skill tool

Skills are optional. If one is missing, use the instruction here and say that you did.

| Skill | Instruction |
|---|---|
| `using-superpowers` | Skip it. Read `HANDOFF.md` and `docs/AGENT_TASKS.md`. |
| `simplify` | "Review this diff for unnecessary complexity, dead code, speculative abstraction and duplicated logic. List concrete removals, then apply the safe ones." |
| `security-review` | "Review this diff for secrets, injection, missing input validation, authorization gaps and unsafe storage of user data. Report file, line and severity, then fix or escalate." |
| `claude-api` | Read the existing provider code first. Preserve prompt caching exactly. Take model IDs from the official docs, never memory. |
| `test-driven-development` | Write a failing test named after the failure. Confirm it fails, implement, run the full suite. |
| `impeccable:shape` | Write a brief of one page or less: user goal, layout, loading, empty and error states, tokens. Confirm it before coding. |
| `impeccable:audit` | "Audit this UI against PRODUCT.md and DESIGN.md: hierarchy, spacing, token-only colors, states, keyboard access and labels. List violations with fixes." |
| `impeccable:harden` | "Walk every state: empty, loading, error, overflow, slow network, revoked permission. Fix the unhandled ones." |
| `frontend-design-system` | Follow the UI rules in `docs/conventions.md` and the tokens in `DESIGN.md`. |
| `subagent-driven-development` | Dispatch one spec at a time. Review each diff against its spec before the next. |
| `finishing-a-development-branch` | Run the checks, push, open a draft PR, stop. |
| Stack-specific skills | Follow `docs/conventions.md`. If the skill was needed, say so in the PR. |

## Keeping files current

| File | Update when |
|---|---|
| `HANDOFF.md` | After a milestone and before `/clear` |
| `docs/AGENT_TASKS.md`, `docs/tasks/` | Task state changes |
| `docs/decisions.md` | A choice would look odd without its reason |
| `docs/environment.md` | In the same commit as a new variable |
| `docs/architecture.md`, `docs/conventions.md` | The stack or structure changes. Ask Claude to refresh them from the code. |
| `docs/service-ceilings.md` | You add or change use of an external service |
| `docs/agent-roster.json` | Models change. The session brief warns after 60 days. |
| `PRODUCT.md`, `DESIGN.md` | The brand or product direction changes |
