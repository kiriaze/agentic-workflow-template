# Agentic Workflow Template

A starter kit that gives AI coding agents a shared set of rules, a memory and some brakes.
It works with Claude Code, Codex and any agent that reads `AGENTS.md`.

## Explain it like I'm 5

Imagine a very fast helper who builds things for you. The helper is good, but forgets everything
overnight and sometimes throws away the wrong box.

This kit gives the helper:

- **A rule book**, so it works the way you like.
- **A notebook**, so tomorrow it knows what it did today.
- **A list of reasons**, so it does not undo something you chose on purpose.
- **Its own workbench**, so it does not make a mess on yours.
- **A "stop and ask" button**, for when it is about to throw something away.

The helper does the building. You say what to build, and nothing is finished until you say so.

**What it is not:** an app, a library or an AI. It is a small set of text files and scripts copied
into your project. It lowers the chance of accidents but cannot prevent every one.

## What you get

| Idea | Files |
|---|---|
| Rule book | `AGENTS.md` (`CLAUDE.md` points to it), `docs/conventions.md` |
| Notebook | `HANDOFF.md`, `docs/AGENT_TASKS.md`, `docs/tasks/`. Shown to the agent at the start of each session. |
| Reasons | `docs/decisions.md` |
| Workbench | Separate Git worktrees and draft PRs, described in `docs/workflow.md` |
| Brakes | `.scripts/` and `.git-hooks/`, connected by `.claude/` and `.codex/` |
| Project facts | `PRODUCT.md`, `docs/architecture.md`, `docs/environment.md`, `docs/service-ceilings.md` |
| Models | `docs/agent-roster.json`, one per role |

The brakes stop an agent from editing or committing `src/` on your main branch, and run your tests
before each commit. When an agent tries to delete folders, discard work, force-push or merge a PR,
Claude Code asks you first and Codex is blocked.

## Install

You need Git, Bash and Python 3.

```bash
./setup.sh my-app          # creates ~/Localhost/my-app
```

```bash
./setup.sh ~/Code/my-app   # new or existing project
```

Then:

1. Fill in the `[fill in]` parts of `AGENTS.md`, or ask Claude to do it from your code.
2. Ask Claude to create `.scripts/quality-gates.sh` with your lint, type and test commands. Until it
   exists and is executable, no project tests run at commit time.
3. In Codex, open `/hooks` and [review and trust the hooks](https://developers.openai.com/codex/hooks/#review-and-trust-hooks). Until then Codex runs without them.
4. Start a session. The agent should report the current task and wait for your go-ahead.

After cloning the project on another machine, run `git config core.hooksPath .git-hooks` once.

## Update

Pull the template, then run the same command on a branch of your project.

```bash
./setup.sh ~/Code/my-app
```

| Your file | What happens |
|---|---|
| Missing | Added |
| Never edited | Updated |
| Edited by you | Left alone and listed |

Nothing is deleted. You only need to look at the listed files. To have an agent do it, ask:
"Compare the listed files with the template and suggest which changes we want." Review the result
with `git diff` before you commit.

"Never edited" means the file matches, byte for byte, a version of the same file on the template's
default branch. Keep the template as a full Git clone. Without that history, existing files are left
alone.

## Skills

The rules mention optional Claude Code skills such as `impeccable` and `simplify`. They are not
included or required. `docs/workflow.md` has a plain instruction to use in place of each one.

## Changing this template

Read [docs/decisions.md](docs/decisions.md) first. It records what was tried, what failed and what
we chose to live with.

```bash
bash tests/run.sh
```

This runs every test in parallel in temporary folders. To run it on each commit here, run
`git config core.hooksPath .git-hooks` once.
