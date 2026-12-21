#!/usr/bin/env bash
# Exercise startup against local disposable repositories, even from a Git hook.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/sync-main.sh"
unset $(git rev-parse --local-env-vars)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL
git init -q -b main "$tmp/origin"
cd "$tmp/origin"
echo base > tracked
git add tracked
git commit -qm base
git clone -q . "$tmp/client"
echo upstream > settings.local
git add settings.local
git commit -qm upstream
upstream=$(git rev-parse HEAD)
cd "$tmp/client"

assert_fetch_only() {
  local before
  before=$(snapshot)
  bash "$script"
  [[ $(git rev-parse origin/main) == "$upstream" && $(snapshot) == "$before" ]] ||
    { echo "FAIL: $1 must fetch without changing the checkout" >&2; exit 1; }
  echo "PASS: $1"
}

snapshot() {
  git branch --show-current
  git rev-parse HEAD main
  git status --porcelain
  git diff HEAD
}

git switch -qc feature
assert_fetch_only feature
git switch -q --detach
assert_fetch_only detached
git switch -q main
echo local >> tracked
assert_fetch_only unstaged
git add tracked
assert_fetch_only staged
git restore --staged --worktree tracked
touch untracked
assert_fetch_only untracked
mv untracked "$tmp/"
echo settings.local >> .git/info/exclude
echo private > settings.local
before=$(git rev-parse HEAD)
if bash "$script" > "$tmp/collision.log" 2>&1; then
  echo 'FAIL: fast-forward must stop before overwriting an ignored file' >&2
  exit 1
fi
[[ $(git rev-parse HEAD) == "$before" && $(cat settings.local) == private ]]
echo 'PASS: ignored file collision leaves HEAD and local contents untouched'
mv settings.local "$tmp/"
bash "$script"
[[ $(git rev-parse HEAD) == "$upstream" && $(git branch --show-current) == main ]]
echo 'PASS: clean main fast-forwards'
assert_fetch_only current
git commit -qm local --allow-empty
assert_fetch_only ahead
git -C "$tmp/origin" commit -qm divergent --allow-empty
upstream=$(git -C "$tmp/origin" rev-parse HEAD)
assert_fetch_only divergent
