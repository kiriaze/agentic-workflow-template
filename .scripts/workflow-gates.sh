#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The temporary repositories in these suites must not inherit the caller's index.
unset $(git rev-parse --local-env-vars)
for suite in session-start edit-hooks shell-guard git-hooks sync-main gate-wiring; do
  echo "Checking workflow: $suite"
  bash ".scripts/test-$suite.sh"
done
