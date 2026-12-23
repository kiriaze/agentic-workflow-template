#!/usr/bin/env bash
# PreToolUse guard for Claude Code and Codex shell commands. Fails closed (exit 2).
# "ask" makes Claude Code prompt you. Codex does not support that, so it blocks by default.
python3 -I "$(dirname "$0")/guard-destructive.py" "$@" || exit 2
