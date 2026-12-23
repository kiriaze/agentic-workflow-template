#!/usr/bin/env bash
# Exercise the hooks in a disposable repo, even when called by a parent Git hook.
set -euo pipefail
hooks=$(cd "$(dirname "$0")/../.git-hooks" && pwd)
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
git symbolic-ref HEAD refs/heads/main
git config core.hooksPath /dev/null
git config diff.renames true
mkdir src docs
echo source > src/file.ts
echo instructions > AGENTS.md
git add .
git -c user.name=Fixture -c user.email=fixture@example.org commit -qm "test: seed fixture"

failures=0
check() {
  local name=$1 expected=$2 status=0 output
  shift 2
  output=$("$@" 2>&1) || status=$?
  if [[ $status != "$expected" ]]; then
    printf 'FAIL %s (expected %s, got %s)\n%s\n' "$name" "$expected" "$status" "$output" >&2
    failures=$((failures + 1))
  fi
}

mkdir -p apps/web/src worker/SRC
touch apps/web/src/nested.ts worker/SRC/upper.ts
for file in apps/web/src/nested.ts worker/SRC/upper.ts; do
  git add "$file"
  check "blocks $file on main" 1 "$hooks/pre-commit"
  git restore --staged "$file"
done
git mv src/file.ts docs/file.md
check "blocks rename out of src on main" 1 "$hooks/pre-commit"
git branch -m master
check "blocks rename out of src on master" 1 "$hooks/pre-commit"
git branch -m trunk
git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
check "blocks rename out of src on a custom default branch" 1 "$hooks/pre-commit"
git branch -m feature
check "allows rename on feature branch" 0 "$hooks/pre-commit"
mkdir .scripts
printf '#!/bin/sh\nexit 1\n' > .scripts/quality-gates.sh
chmod +x .scripts/quality-gates.sh
check "runs gates for source renamed to docs" 1 "$hooks/pre-commit"
git mv docs/file.md src/file.ts

awk 'BEGIN {for (i=1; i<=200; i++) print i}' > AGENTS.md
git add AGENTS.md
echo extra >> AGENTS.md
check "allows staged 200 lines despite extra unstaged line" 0 "$hooks/pre-commit"
git add AGENTS.md
echo short > AGENTS.md
check "blocks staged 201 lines despite shorter working copy" 1 "$hooks/pre-commit"
awk 'BEGIN {for (i=1; i<=200; i++) print i; printf "extra"}' > AGENTS.md
git add AGENTS.md
check "counts unterminated last line" 1 "$hooks/pre-commit"
git rm --cached -q AGENTS.md
check "allows AGENTS.md deletion" 0 "$hooks/pre-commit"

for subject in 'feat(ui)!: change layout' 'Merge branch feature' 'Revert "change"'; do
  printf 'invalid subject\n\n%s\n' "$subject" > message
  check "rejects invalid subject despite body containing $subject" 1 "$hooks/commit-msg" message
  printf '%s\n\nbody\n' "$subject" > message
  check "accepts $subject" 0 "$hooks/commit-msg" message
done
exit "$failures"
