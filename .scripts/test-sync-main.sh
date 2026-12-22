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
[[ $(git rev-parse HEAD) == "$before" && $(cat settings.local) == private ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
echo 'PASS: ignored file collision leaves HEAD and local contents untouched'
mv settings.local "$tmp/"
bash "$script"
[[ $(git rev-parse HEAD) == "$upstream" && $(git branch --show-current) == main ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
echo 'PASS: clean main fast-forwards'
assert_fetch_only current
git commit -qm local --allow-empty
assert_fetch_only ahead
git -C "$tmp/origin" commit -qm divergent --allow-empty
upstream=$(git -C "$tmp/origin" rev-parse HEAD)
assert_fetch_only divergent

for default in master release/stable; do
  git -C "$tmp/origin" switch -qc "$default"
  git -C "$tmp/origin" commit -qm "$default" --allow-empty
  git clone -q "$tmp/origin" "$tmp/$default"
  cd "$tmp/$default"
  if [[ "$default" == master ]]; then
    git remote set-head origin -d
  else
    git remote set-head origin main
  fi
  git -C "$tmp/origin" commit -qm newer --allow-empty
  bash "$script"
  [[ $(git rev-parse HEAD) == "$(git -C "$tmp/origin" rev-parse HEAD)" ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
  mkdir src
  touch src/test.ts
  git add src/test.ts
  payload=$(printf '{"cwd":"%s","file_path":"src/test.ts"}' "$PWD")
  edit=0 commit=0
  bash "$(dirname "$script")/check-branch.sh" <<< "$payload" || edit=$?
  sh "$(dirname "$script")/../.git-hooks/pre-commit" || commit=$?
  [[ $edit == 2 && $commit == 1 ]] ||
    { echo "FAIL: $default must block edits and commits (got $edit, $commit)" >&2; exit 1; }
  git switch -qc task
  bash "$(dirname "$script")/check-branch.sh" <<< "$payload"
  sh "$(dirname "$script")/../.git-hooks/pre-commit"
  git commit -qm task
  before=$(git rev-parse HEAD)
  git -C "$tmp/origin" commit -qm latest --allow-empty
  bash "$script" --worktree feat/new
  [[ $(git rev-parse HEAD) == "$before" ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
  [[ $(git -C .claude/worktrees/feat/new rev-parse HEAD) == "$(git -C "$tmp/origin" rev-parse HEAD)" ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
  [[ -z $(git for-each-ref --format='%(upstream)' refs/heads/feat/new) ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
  echo "PASS: $default sync and independent task worktree with missing or stale origin/HEAD"
done

git init -q -b trunk "$tmp/local"
cd "$tmp/local"
bash "$script"
if bash "$script" --worktree feat/new; then
  echo 'FAIL: creating a worktree requires an initial commit' >&2
  exit 1
fi
git commit -qm seed --allow-empty
bash "$script" --worktree feat/new
[[ $(git -C .claude/worktrees/feat/new rev-parse HEAD) == "$(git rev-parse HEAD)" ]] || { echo "FAIL at line $LINENO" >&2; exit 1; }
echo 'PASS: local-only startup and worktree after initial commit'
git remote add origin "$tmp/missing"
if bash "$script" --worktree feat/offline 2>/dev/null; then
  echo 'FAIL: unreachable origin must not silently use local HEAD' >&2
  exit 1
fi
echo 'PASS: unreachable origin blocks worktree creation'

git init -q --bare "$tmp/empty"
git remote set-url origin "$tmp/empty"
bash "$script" --worktree feat/empty
[[ $(git -C .claude/worktrees/feat/empty rev-parse HEAD) == "$(git rev-parse HEAD)" ]] || exit 1
echo 'PASS: empty origin uses local HEAD'
git remote set-url origin "$tmp/origin"
git init -q -b release/stable "$tmp/unborn"
cd "$tmp/unborn"
git remote add origin "$tmp/origin"
bash "$script"
if git rev-parse --verify --quiet HEAD >/dev/null; then
  echo 'FAIL: fetching must leave an unborn checkout alone' >&2
  exit 1
fi
echo 'PASS: remote fetch leaves unborn checkout alone'
