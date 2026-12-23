## Plan for #6: fix the four upgrade failures

**Approved** · `fix` · `chore/simplify-workflow` · one focused commit per task, all in #6

| Task | Files | Done when |
|---|---|---|
| Update only files matching the same path's published history | `setup.sh`, `tests/setup.sh`, `README.md` | Content from another path or an unmerged branch is preserved, and so is everything without history |
| Stop before changing anything when a kept hook runs the old suites | `setup.sh`, `tests/setup.sh` | The project is byte-identical after the stop, and a real commit works after migration with custom checks active |
| Keep the old brief throttled and report unwired guards | `setup.sh`, `tests/setup.sh` | Custom settings are unchanged and each missing guard is named |
| Catch `gh` merge and delete with a repository option | `.scripts/guard-destructive.py`, `tests/shell-guard.sh` | Blocked in Codex mode, prompted in Claude mode |
| Restore the xhigh security review rule | `docs/agent-roster.json`, `docs/workflow.md` | Roster and guide both state it |
| Record decisions | `AGENTS.md`, `docs/decisions.md` | No-remote case covered, reproducible defects accepted as evidence |

**Verify:** all six suites locally, both CI platforms, upgrades from `a31639e` and `1d914b3`.

**Decided:** shared tests stay in the template repository only.

**Dropped:** standalone verification mode, pinned Codex CLI in CI, legacy file pinning, worktree
documentation refactor. A change under `.codex/` needs local `tests/codex-config.sh` output.

**Not fixed:** commands inside a quoted substitution are not inspected.
