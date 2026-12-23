# Decisions

What we decided about this template, when and why. Read this before undoing or redesigning
something. Newest first. If a decision is reversed, mark the old entry "Replaced" and say why.
Projects get their own empty copy of this file, not this one.

**The goal:** make AI development reliable with less supervision, without the workflow becoming a
project of its own. A change that adds upkeep needs a real failure behind it.

## 2026-12-21: Simplify once, then stop
**Why:** the workflow had more test code (616 lines) than hook and script code (478). One adopting project needed
a 979-line PR to adopt one update.
**Rule:** change this template only for a defect that happened in a real project or that you can
reproduce. Show the failure or the reproduction in the PR. (Reproducible defects added 2026-12-22.)

## 2026-12-21: The installer never overwrites edited files
**Why:** it used to replace every file, keep backups and generate a migration task. In a test, a live
task and a rule protecting `.env` were replaced, and the migration task mentioned neither.
**Now:** a file is updated only if its bytes match a version of the same path on the template's
default branch. Otherwise it is left alone and listed. Matching bytes cannot show intent.
**Trade-off:** files a project has edited do not receive template changes automatically.
**Do not:** add automatic merging, backups or version tracking. Each brings back ways to lose work.

## 2026-12-22: Old hooks and old settings are handled before copying
**Why:** rehearsed upgrades blocked every commit, ran the brief on every message and left new
guards unconnected.
**Now:** the installer stops, changing nothing, if a kept hook runs the old test suites. It keeps the
brief script that fits the project's settings, and names each guard the settings do not call.
**Do not:** edit project settings or hooks, or hold back groups of files to keep old hooks working.

## 2026-12-22: Codex config changes need local evidence
**Why:** CI has no Codex CLI, so it skips the strict config suite. Pinning one there adds upkeep.
**Now:** a PR that changes `.codex/` includes the `tests/codex-config.sh` output from a machine with
the CLI.

## 2026-12-21: The destructive command guard is a pattern list
**Why:** commit `d861c4e` replaced patterns with a shell parser. It caught new forms but let through
`timeout 5 rm -rf src`, backticks and anything after a stray quote, which patterns had caught.
**Now:** patterns match anywhere in a command. Claude Code asks the user. Codex cannot ask, so it
blocks. If the guard itself fails, the command is blocked.
**Trade-off:** some false alarms. Each costs one prompt.
**Do not:** rebuild a shell parser. To cover a missed form, add a pattern and a test case.

## 2026-12-21: Agents confirm the next step at session start
**Why:** this is a deliberate safeguard. It catches a stale handoff or wrong priority before any work
happens. A review once listed it as unwanted supervision. That was wrong.
**Do not:** remove it to save time.

## 2026-12-21: One model per role
**Why:** routing had four layers of overrides, a table of 20 steps by 6 models, and a test that mostly
restated the JSON. Nothing enforced any of it.
**Now:** four roles and one sentence on when to use the strongest model. That includes every xhigh
security review.

## 2026-12-21: Template tests stay in this repository
**Why:** projects received six test suites for code they did not write, run in their commit hook.
**Trade-off:** a project that edits a shared script must test that edit itself.
**Confirmed:** 2026-12-22, replacing an earlier preference to copy the shared tests into projects.

## 2026-12-21: Plain Git commands instead of `sync-main.sh`
**Why:** 67 lines of script and 139 of tests wrapped two Git commands.
**Trade-off:** a renamed default branch needs `git remote set-head origin -a`.

## 2026-07-16: Hooks block with exit code 2
**Why:** Claude Code treats exit 1 as a warning and continues. The first branch guard used 1 and
never blocked anything.

## 2026-07-16: Documentation-only commits skip the project gate
**Why:** they cannot break a build, and slow commits push people to skip checks.

## Known issues we accept

- **The guard is not a sandbox.** Scripts, `python -c` and piped input can still delete files. Use the
  tool's own sandbox and keep work pushed.
- **Quoted command substitutions are not inspected.** A command inside `"$(...)"` reads as message
  text. Catching it means parsing shell syntax, which we do not want to do.
- **"Agents never merge" is partly trust.** The guard covers `gh pr merge`, but not pushes to the default
  branch, because docs may go there directly. `src/` is still blocked at commit. GitHub branch protection
  is the real fix. It is off for this repository, and private repositories need a paid plan.
- **A missing or non-executable `quality-gates.sh` is skipped silently.** Check it after setup.
- **Codex skips new or changed hooks until you trust them** with `/hooks`.
- **This repository does not list its own work in `AGENT_TASKS.md` or `HANDOFF.md`.** Both are copied
  into new projects, so they stay blank here. PRs and this file are the record.
