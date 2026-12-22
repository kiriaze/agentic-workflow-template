#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
# Trust only a disposable, empty repository. No real hooks or user credentials.
mkdir -p "$home/project/.codex"
cp "$root/.codex/config.toml" "$home/project/.codex/config.toml"
cd "$home/project"
env -i PATH="$PATH" HOME="$home" git init -q
printf '[projects."%s"]\ntrust_level = "trusted"\n' "$(pwd -P)" > "$home/config.toml"

# Validate a real project layer independently of the calling checkout.
isolated_codex() {
  env -i PATH="$PATH" HOME="$home" CODEX_HOME="$home" codex "$@"
}

# Empty stdin stops execution after config validation, before a model request.
if output=$(isolated_codex exec --strict-config --ephemeral </dev/null 2>&1); then
  echo "Expected Codex to reject empty stdin" >&2
  exit 1
fi
if ! grep -Fxq 'No prompt provided via stdin.' <<<"$output"; then
  printf '%s\n' "$output" >&2
  exit 1
fi

features=$(isolated_codex features list)
if ! grep -Eq '^computer_use[[:space:]].*[[:space:]]false$' <<<"$features"; then
  echo "Expected computer_use to be disabled" >&2
  exit 1
fi
