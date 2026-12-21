#!/usr/bin/env bash
# PostToolUse for Claude edits and Codex patches. Only use the local ESLint installation.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -x node_modules/.bin/eslint ]] || exit 0
while IFS= read -r file; do
  node_modules/.bin/eslint --fix -- "$file" || true
done < <(python3 -I .scripts/edit-paths.py lint)
