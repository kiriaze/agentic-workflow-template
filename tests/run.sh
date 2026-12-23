#!/usr/bin/env bash
# Run every suite at once. Each one uses its own temporary folder.
set -uo pipefail
cd "$(dirname "$0")"
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
suites=(shell-guard edit-hooks git-hooks session-start setup)
if command -v codex >/dev/null 2>&1; then
  suites+=(codex-config)
else
  echo "SKIP codex-config (Codex CLI not installed)"
fi
pids=()
for suite in "${suites[@]}"; do
  bash "$suite.sh" > "$logs/$suite" 2>&1 &
  pids+=($!)
done
failed=0
for i in "${!suites[@]}"; do
  if wait "${pids[$i]}"; then
    echo "PASS ${suites[$i]}"
  else
    echo "FAIL ${suites[$i]}"
    cat "$logs/${suites[$i]}"
    failed=1
  fi
done
exit "$failed"
