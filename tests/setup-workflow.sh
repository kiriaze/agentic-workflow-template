#!/usr/bin/env bash
# Exercise the installer itself, without shipping installer tests to projects.
set -euo pipefail
cd "$(dirname "$0")/.."
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Use a fixture template so no local settings or worktrees are copied into tests.
source_dir="$tmp/template"
mkdir -p "$source_dir/.claude/worktrees/other" "$source_dir/.github/workflows"
cp -R .scripts .git-hooks .codex docs *.md setup.sh "$source_dir/"
cp .claude/settings.json "$source_dir/.claude/"
cp .github/PULL_REQUEST_TEMPLATE.md "$source_dir/.github/"
echo local > "$source_dir/.claude/settings.local.json"
echo private > "$source_dir/.claude/worktrees/other/data"
echo template-only > "$source_dir/.github/workflows/self-test.yml"
for kind in fresh existing; do
  app="$tmp/$kind project"
  mkdir -p "$app/.scripts"
  if [[ "$kind" == existing ]]; then
    echo 'Existing handoff' > "$app/HANDOFF.md"
    printf 'user-rule' > "$app/.gitignore"
    printf '#!/bin/sh\ntest -f project-specific-file\n' > "$app/.scripts/quality-gates.sh"
    chmod +x "$app/.scripts/quality-gates.sh"
    cp "$app/.scripts/quality-gates.sh" "$tmp/original"
  fi
  bash "$source_dir/setup.sh" "$app" > "$tmp/$kind.log"
  (
    cd "$app"
    bash .scripts/session-start.sh > "$tmp/brief"
    test ! -e .claude/settings.local.json || { echo "Leaked local settings"; exit 1; }
    test ! -e .claude/worktrees || { echo "Leaked worktree"; exit 1; }
    test ! -e .github/workflows/self-test.yml || { echo "Leaked template CI"; exit 1; }
    git check-ignore -q .claude/worktrees/task/file
    git check-ignore -q .claude/settings.local.json
    python3 - <<'PYTEST'
import json
with open(".claude/settings.json") as settings:
    rules = json.load(settings)["permissions"]["deny"]
assert {"Edit(.next/**)", "Edit(*.tsbuildinfo)"} <= set(rules)
assert "Edit(tsconfig.tsbuildinfo)" not in rules
assert not any(rule.startswith("Write(") for rule in rules)
PYTEST
    if [[ "$kind" == fresh ]]; then
      bash .scripts/test-edit-hooks.sh --template-hooks
    else
      # Downstream hooks can repeat, wrap or re-quote a template command.
      # Project self-tests must never execute these custom commands.
      python3 - <<'PYHOOK'
import json
from pathlib import Path
for path in (Path(".codex/hooks.json"), Path(".claude/settings.json")):
    config = json.loads(path.read_text())
    hooks = config["hooks"]["SessionStart"][0]["hooks"]
    original = hooks[0]["command"]
    hooks.extend([{"type": "command", "command": "exit 95; " + original}] * 2)
    hooks.append({"type": "command", "command": "exit 97; " + original + " || exit 98"})
    hooks[0]["command"] = "exit 96; bash '.scripts/session-start.sh'"
    path.write_text(json.dumps(config))
PYHOOK
      grep -Fxq 'user-rule' .gitignore
      cmp "$tmp/original" .scripts/quality-gates.sh
      test -f docs/tasks/TASK-000-adapt-scaffold.md
      grep -q '^| TASK-000 ' "$tmp/brief"
    fi
    # Self-tests must never run additional hooks installed by a project.
    printf '#!/bin/sh\nexit 97\n' > .git-hooks/prepare-commit-msg
    chmod +x .git-hooks/prepare-commit-msg
    bash .scripts/workflow-gates.sh
  )
done
