#!/usr/bin/env bash
# Both clients block PreToolUse only on exit 2, including parser errors.
set -eu
python3 -I "$(dirname "$0")/edit-paths.py" check || exit 2
