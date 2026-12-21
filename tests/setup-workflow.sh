#!/usr/bin/env bash
# Exercise the installer itself, without shipping installer tests to projects.
set -euo pipefail
cd "$(dirname "$0")/.."
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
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
  bash setup.sh "$app" > "$tmp/$kind.log"
  (
    cd "$app"
    bash .scripts/session-start.sh > "$tmp/brief"
    git check-ignore -q .scripts/.session-* || { echo "Session marker visible in $kind project"; exit 1; }
    git check-ignore -q .claude/worktrees/task/file
    if [[ "$kind" == existing ]]; then
      grep -Fxq 'user-rule' .gitignore
      cmp "$tmp/original" .scripts/quality-gates.sh
      test -f docs/tasks/TASK-000-adapt-scaffold.md
      grep -q '^| TASK-000 ' "$tmp/brief"
    fi
    bash .scripts/workflow-gates.sh
  )
done
