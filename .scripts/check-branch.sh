#!/usr/bin/env bash
# PreToolUse for Claude edits and Codex patches on protected branches.
set -uo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BRANCH=$(git -C "$PROJECT_ROOT" branch --show-current 2>/dev/null || echo "")
[[ "$BRANCH" != "main" && "$BRANCH" != "master" ]] && exit 0

FILE_PATHS=$(python3 "$PROJECT_ROOT/.scripts/edit-paths.py" check) || exit 2
# Exit 2 + stderr is the blocking convention for CC PreToolUse hooks
# (exit 1 is non-blocking and would let the write go through).
while IFS= read -r FILE_PATH; do
  if [[ "$FILE_PATH" == *"/src/"* || "$FILE_PATH" == src/* ]]; then
    {
      echo "BLOCKED: Cannot write to src/ directly on '$BRANCH'."
      echo "Create a feature branch before modifying source files:"
      echo "  git worktree add -b feat/<task-name> .claude/worktrees/<task-name>"
      echo "File attempted: $FILE_PATH"
    } >&2
    exit 2
  fi
done <<< "$FILE_PATHS"

exit 0
