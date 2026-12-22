# Multi-Agent Rules

## Roles and model assignments

> Model assignments, effort overrides, and task-type routing are defined in **`docs/agent-roster.json`** — the single source of truth. Never hardcode model names elsewhere.

| Role | Responsibilities |
|---|---|
| **Orchestrator** | Plans, decomposes tasks, writes implementer specs, delegates work, reviews final diffs. Does not write production code directly. |
| **Implementer** | Writes code per spec. Receives a focused prompt: exact files to touch, what to change, what to preserve, which skill rules apply. |
| **Reviewer** | Checks diff against spec. Runs type-check + lint + tests. Invokes `simplify` and `security-review` where applicable. |
| **Researcher** | Read-only — codebase exploration, file lookups, web research. Returns findings to orchestrator. Never modifies files. |

**Either CC or Codex can fill any role.** `agent-roster.json` has `cc` and `codex` fields for all four roles. The recommended defaults are CC as Orchestrator/Reviewer (it has hooks, browser access, and interactive capability) and Codex as Implementer (it runs unattended in isolated worktrees). `.codex/config.toml` sets Codex's own session model — this is a platform default, not roster-managed; the roster governs what model the orchestrator *requests* when spawning subagents.

### Model selection at runtime

At session start, read `docs/agent-roster.json`.

Set effort before selecting a model. Routine `security_review` tasks that follow an established pattern default to `high` (Mid). Use `security_review` with `xhigh` (Frontier) for novel auth or key handling, any other novel security analysis, or security-critical work, even if the spec omits effort or says `high`.

For both Claude Code (`cc`) and Codex (`codex`), use the first matching entry in roster `priority` order.

1. Look up `routing.task_effort_overrides[task_type][effort]`. The value names a role. Use `roles[value][provider]` for the model only. Keep the assigned role and its responsibilities.
2. Check `routing.task_type_overrides[task_type][provider]`.
3. Check `routing.effort_overrides[role][effort][provider]`.
4. Fall back to `roles[role][provider]`.

**Task type labels** (set in `AGENT_TASKS.md` per task row):
`architecture` | `security_review` | `ui_visual` | `docs_config` | `implementation` (default) | `research`

When a new model version ships, update **`docs/agent-roster.json`** only — all other files reference it.

---

## Worktree guidelines

- Use `isolation: "worktree"` for **every agent that modifies files**. No exceptions.
- Do **not** use worktrees for read-only agents (Researcher, Explore). They run in the main tree.
- The Orchestrator stays in the main tree and coordinates.
- Each Implementer runs in its own worktree (isolated branch), preventing conflicts on parallel work.
- Worktrees are auto-cleaned if the agent makes no changes.
- After an Implementer completes, the Orchestrator reviews the diff before any PR is opened.

---

## Handoff protocol

**Orchestrator → Implementer prompt must include:**
- Exact files to touch (absolute paths)
- What to change and why
- What **not** to change
- Which skill rules apply (TDD? security-review? supabase?) — with `docs/model-tiers.md` fallbacks for harnesses without the Skill tool
- Acceptance criteria — how to know the task is done correctly
- `task_type` label so the roster can select the right model

Use `docs/plans/planning-template.md` as the canonical format for writing plans before handing off to implementers. Once a plan is approved, add one row to `docs/AGENT_TASKS.md` and create `docs/tasks/TASK-NNN.md` — that is the live spec Codex and subagent Implementers execute against.

**Implementer → completion handoff must include:**
- Summary of changes made
- Files touched
- Any open questions or edge cases discovered

Keep the completion handoff condensed (~1-2K tokens): reference files and commits — never paste file contents the reviewer can read from the diff.

The **Reviewer** receives: original spec + diff — not the full conversation history.

---

## Skill invocations during execution

- When the Orchestrator has an approved plan with independent tasks → invoke `subagent-driven-development`. This dispatches each task to a fresh implementer subagent with two-stage review (spec compliance first, then code quality). Do not attempt to manually orchestrate what this skill handles.
- When implementation is complete and all quality gates pass → invoke `finishing-a-development-branch`. This runs final verification, presents merge/PR options, and handles branch cleanup. Do not manually replicate this flow.

---

## Git workflow

Agents follow this workflow on every task automatically.

**1. Run the startup command manually from the repository root.**

The helper reads the default branch from the remote HEAD and fetches that branch.
Only a clean local checkout of that branch can fast-forward.
Feature branches, detached HEAD, dirty checkouts and divergent branches stay unchanged.
Resolve any remote errors before creating a worktree. Without an origin or with an empty origin, startup leaves the checkout unchanged.

```bash
bash .scripts/sync-main.sh
```

**2. Create a separate worktree for a new task.** Resume existing tasks in their assigned worktrees.

```bash
bash .scripts/sync-main.sh --worktree [branch-name]
cd ".claude/worktrees/[branch-name]"
```

The helper runs `git worktree add --no-track` from the fetched default branch so a task never tracks that branch. Without an origin or with an empty origin, it uses local `HEAD`. Create an initial commit first in a new repository.

Branch examples

```
feat/short-description   # new features
fix/short-description    # bug fixes
chore/short-description  # non-code changes
```

**3. Commit when the task is complete and validated:**
- `npx tsc --noEmit` — clean
- `npm run lint` — clean
- `npm test` — all pass
- Conventional commit, subject ≤ 72 characters
- No AI attribution

**4. Push branch and open a draft PR** with a body matching `.github/PULL_REQUEST_TEMPLATE.md`:
```bash
git push origin <branch-name>
gh pr create --draft --title "<conventional title>" --body "$(cat <<'EOF'
## Summary
- <bullets>

## Evidence
<see .github/PULL_REQUEST_TEMPLATE.md>
EOF
)"
```

**5. Agents do not merge into the default branch. A human reviews, approves, and merges.**

**6. After human merges:** clean up the worktree and local branch, then refresh from origin:
```bash
git worktree remove .claude/worktrees/[branch-name]
git branch -d [branch-name]
bash .scripts/sync-main.sh
```

**7. Exception — trivial changes** (typo, config value, single-line non-logic edit, docs):
Commit directly to the default branch and push immediately. No branch or PR needed. State "No plan needed: <reason>" (see `AGENTS.md` § Workflow).

---

## Parallel agent work

When the Orchestrator spawns multiple Implementers in parallel:
- Each gets its own worktree and uniquely named branch to avoid collision
- The Orchestrator opens a separate PR per branch
- PRs are merged in dependency order if there are dependencies; independent PRs can merge in any order

---

## Session limits and task scoping (all delegated implementers)

**Complexity ceiling:** every task delegated to a mid- or small-tier model must meet the
decomposition rules and per-task complexity ceiling in **`docs/model-tiers.md`** — exact file
list, do-not-touch list, concrete acceptance criteria, no open-ended exploration, ≤5 files /
≤~300 changed lines / one outcome. That file also defines the model floor per task type.

**Codex configuration.** In a trusted project, `.codex/config.toml` selects the direct-session model and disables the CLI computer-use feature. Approval and sandbox policies come from the user's settings and managed requirements. The project file does not provide file access controls, automatic context includes or a token warning. Review project hooks before trusting them. If the session brief is missing, read HANDOFF.md and docs/AGENT_TASKS.md directly.

In the template repository, run `bash tests/codex-config.sh` after editing the config. It checks an isolated trusted project with the installed CLI and stops before sending a prompt. See the [Codex configuration reference](https://developers.openai.com/codex/config-reference/). Context limits and pricing vary by model and plan.

**How to scope delegated tasks:**
- One spec file in `docs/tasks/` = one implementer session. If a spec would pull in more than 3-4 large files of context, split it.
- Do **not** give an implementer open-ended exploration prompts. The Orchestrator does exploration (Researcher role); the implementer receives a precise spec with exact file paths.
- Avoid loading the full `docs/` folder into context unless genuinely needed. Point the implementer to its specific spec file.
- If a task requires reading many files before writing, have the Researcher agent pre-summarize and include the summary in the spec rather than making the implementer re-read everything.

**`docs/tasks/TASK-NNN.md` is the implementer entry point.** Each spec is self-contained:
files to touch, what to change, what not to touch, acceptance criteria. The implementer should
need nothing outside the spec file + the files listed in it.
