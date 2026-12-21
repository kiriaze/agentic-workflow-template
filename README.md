# Agentic Workflow Template

A universal scaffold for AI-agent-driven development. Sets up the full multi-agent workflow — Claude Code, Codex, and any agent that reads `AGENTS.md` — in under a minute.

## What it sets up

| File / Dir | Purpose |
|---|---|
| `AGENTS.md` | Behavioral contract for all agents: rules, skill triggers, workflow, multi-agent roles |
| `CLAUDE.md` | Claude Code entry point — loads `AGENTS.md` via `@` reference |
| `PRODUCT.md` | Design context stub: product purpose, visual direction, tone, accessibility baseline |
| `HANDOFF.md` | Session continuity: current task, next steps, known issues, environment state, session log |
| `.scripts/` | Shared hook scripts used by both `.claude/` and `.codex/`: session-start, branch protection, auto-lint |
| `.claude/` | Permissions and hook wiring (hooks call `.scripts/`); worktrees |
| `.git-hooks/` | Conventional commit enforcement + blocks `src/` commits directly on `main` |
| `.github/` | PR template: Summary, Evidence table, quality gate checklist |
| `.codex/` | Codex model preference and project hooks. Review the hook definitions before enabling them. |
| `docs/` | Architecture, conventions, environment, multi-agent rules, planning templates, workflow guide, task specs |
| `docs/agent-roster.json` | Single source of truth for model assignments by role, effort level, and task type (`last_verified` freshness-checked by the session-start hook) |
| `docs/model-tiers.md` | Model floors per task type, skill-less fallback prompts for every skill step, task-decomposition rules + complexity ceiling for mid/small models |
| `docs/plans/` | `planning-template.md` + filled-in `example-plan.md` for Orchestrator → Implementer handoffs |
| `docs/tasks/` | One spec file per active task (`TASK-NNN.md`); deleted on merge — PR history is the record |
| `.gitignore` | Keeps existing rules and adds ignores for backups, session markers and worktrees |

## Usage

```bash
# New project under ~/Localhost/
./setup.sh my-app

# Explicit path
./setup.sh ~/Code/my-app
./setup.sh ./my-app
```

## Upgrade an existing project

Rehearse the upgrade in a disposable directory. The installer overwrites managed files, creates timestamped backups under `.scaffold-backups/` and configures Git hooks. Keep a private backup of local edits and ignored settings separately. Never run the installer over a linked worktree.

Run these commands from a project checkout. Set `template` to the local template clone and `base` to the last adopted template commit recorded by the project. For a first migration, inspect the whole revision instead of comparing with a previous one.

```bash
template="$HOME/scripts/agentic-workflow-template"
git -C "$template" fetch origin
target=$(git -C "$template" rev-parse origin/HEAD)
git -C "$template" diff --stat "${base:?set the previous revision}" "$target"
stage=$(mktemp -d)
mkdir "$stage/template" "$stage/project"
git -C "$template" archive "$target" | tar -xf - -C "$stage/template"
git archive HEAD | tar -xf - -C "$stage/project"
bash "$stage/template/setup.sh" "$stage/project"
```

Review the generated TASK-000 checklist and backups in the copy. Port reviewed changes to a separate project branch. Preserve custom hooks, permissions, active specs, design context, project tests and the existing handoff. Never copy the staging Git directory or backups. Run both workflow and project tests and record the adopted commit in the project's upgrade notes before review.

## Activate project hooks

In the Codex CLI, open `/hooks` and [review and trust each changed definition](https://developers.openai.com/codex/hooks/#review-and-trust-hooks). Codex skips untrusted definitions. Check the scripts first. Start a new session in the project and confirm that the brief lists active tasks. Claude Code uses `CLAUDE_PROJECT_DIR`. Codex uses the session directory in its hook input to locate the Git checkout, independently of the shell's current directory.

## After setup

**Upgrading an existing project?** `setup.sh` automatically creates `docs/tasks/TASK-000-adapt-scaffold.md` when it detects backed-up files. On your first Claude Code session the session-start hook injects it — Claude reads the backups, fills in all `[fill in]` placeholders, and reports what was migrated vs what still needs manual input. No copy/paste required.

**Fresh project:**

1. `cd <project-dir>` and open Claude Code
2. The session-start hook automatically injects `HANDOFF.md` + active tasks on your first prompt
3. Run `git config core.hooksPath .git-hooks` if you didn't use `setup.sh` (the script does this automatically)
4. Fill in the `[fill in]` placeholders in `AGENTS.md` (commands, stack-specific skill triggers, deployment) — or ask Claude to do it based on your stack
5. Once your stack is scaffolded, ask Claude to update `docs/architecture.md`, `docs/conventions.md`, and `docs/environment.md` from the codebase — these are AI-updatable on demand at any time, not just at setup
6. For UI/design work: run `impeccable teach` (or equivalent) to generate full `PRODUCT.md` and `DESIGN.md`
7. Commit: `git add -A && git commit -m 'chore: initial scaffold'`

**Upgrading (step 0 ran):** steps 4–5 above are handled by Claude automatically. Review the migration report, fill any gaps, then run `impeccable teach` (or equivalent) if `PRODUCT.md` needs a full refresh.

## Stack-agnostic by design

`AGENTS.md` ships with typed placeholders for commands, conventions, skill triggers, and deployment target. No stack decisions are forced at scaffold time — populate them once you know what you're building.

## What's not included

- **Skills** — live globally in `~/.claude/skills/`. Shared across all projects; not copied per-project.
- **Global Claude settings** — `~/.claude/settings.json` governs global permissions. Never touched by this script.
- **`settings.local.json`** — machine-local permission allowlists accumulate here as you work; gitignored and not scaffolded. Generic approvals (git, gh) belong in your global `~/.claude/settings.json` instead.

## Optional skill integrations

This template references several Claude Code skills. None are required — the system degrades gracefully without them. Install what fits your workflow.

| Skill | What it provides | If unavailable |
|---|---|---|
| `impeccable` | Design brief (`impeccable:shape`), UI audit, harden; generates `PRODUCT.md` + `DESIGN.md` | Write a short design brief manually before UI code; stub or skip `PRODUCT.md`/`DESIGN.md` |
| `using-superpowers` | Establishes skill awareness at session start | Skip — CC proceeds without it |
| `subagent-driven-development` | Dispatches parallel implementation tasks to Implementer agents | Manually spawn each implementer agent per task |
| `finishing-a-development-branch` | Final verification + PR options after implementation | Run quality gates manually; open PR with `gh pr create` |
| `simplify` | Post-implementation code quality pass | Ask inline: "review this diff for unnecessary complexity" |

The full skill-less fallback map — every skill step, for any harness without a Skill tool — lives in `docs/model-tiers.md`.

Skills live in `~/.claude/skills/` and are shared across all your projects. To add one, copy the skill file there. If you keep skills in a separate directory (e.g. `~/.agents/skills/`), symlink it: `ln -sf ~/.agents/skills ~/.claude/skills`.

## Repo structure

```
setup.sh                          ← Scaffold script
AGENTS.md                         ← Master agent rulebook (behavioral contract)
CLAUDE.md                         ← CC entry point (@AGENTS.md)
PRODUCT.md                        ← Design context stub (fill in or run impeccable teach)
HANDOFF.md                        ← Session continuity template
.claude/
  settings.json                   ← Permissions + hook wiring (calls .scripts/)
.git-hooks/
  pre-commit                      ← Blocks src/ commits on main/master
  commit-msg                      ← Enforces conventional commit format
.github/
  PULL_REQUEST_TEMPLATE.md        ← Evidence table + quality gate checklist
.scripts/
  session-start.sh              ← Injects HANDOFF.md + active tasks + roster freshness (shared by CC and Codex)
  check-branch.sh               ← Blocks src/ writes on main (shared by CC and Codex)
  auto-lint.sh                  ← Auto-lint on .ts/.tsx edits (shared by CC and Codex)
  guard-destructive.sh          ← Blocks rm -r / reset --hard / force-push pending user approval
.codex/
  config.toml                     ← Codex model, approval mode, context includes, token limit
  hooks.json                      ← Codex hook wiring (calls .scripts/)
docs/
  workflow.md                     ← How human, CC, and Codex work together end-to-end
  architecture.md                 ← Stack, routes, hooks (fill in per project)
  conventions.md                  ← Coding and UI conventions (fill in per project)
  environment.md                  ← Environment variables (fill in per project)
  multi-agent.md                  ← Worktrees, model selection, handoff protocol, git workflow
  model-tiers.md                  ← Model floors, skill-less fallbacks, decomposition rules, validation matrix
  service-ceilings.md             ← External service quotas + scaling roadmap (fill in per project)
  agent-roster.json               ← Model assignments by role, effort, and task type
  AGENT_TASKS.md                  ← Live task registry with active/completed rows
  plans/
    planning-template.md          ← Orchestrator → Implementer handoff format
    example-plan.md               ← Filled-in example plan
  tasks/                          ← Individual task spec files (TASK-NNN.md); empty at scaffold time
```


## Checking workflow changes

Run `bash .scripts/workflow-gates.sh` for hook, commit and synchronization tests.
Run `bash tests/setup-workflow.sh` to test fresh and existing projects in temporary directories.
Changes under `.scripts/`, `.git-hooks/`, `.codex/` or `.claude/` run the shared suite. Non-documentation commits also run the executable project gate when configured.
Run `bash .scripts/sync-main.sh` to fetch the default branch and fast-forward only a clean checkout of that branch.
