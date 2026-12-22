#!/usr/bin/env bash
# Run from the repository root. Never switch branches or integrate into a task.
set -euo pipefail
task=
if [[ $# == 2 && $1 == --worktree && -n $2 ]]; then
  task=$2
  if [[ $(git check-ref-format --branch "$task") != "$task" ]]; then
    echo "Invalid task branch: $task" >&2
    exit 1
  fi
elif [[ $# != 0 ]]; then
  echo "Usage: bash .scripts/sync-main.sh [--worktree branch]" >&2
  exit 1
fi

git rev-parse --show-toplevel >/dev/null
base=HEAD
if git remote get-url origin >/dev/null 2>&1; then
  # Query the remote directly because origin/HEAD may be missing or stale.
  refs=$(git ls-remote --symref origin HEAD 'refs/heads/*')
  branch=$(printf '%s\n' "$refs" | awk '$1=="ref:" && $2 ~ /^refs\/heads\// && $3=="HEAD" {sub(/^refs\/heads\//,"",$2); print $2}')
  if [[ -n "$branch" ]]; then
    base="refs/remotes/origin/$branch"
    git fetch origin "+refs/heads/$branch:$base"
    # Both branch guards consult this local ref without a network request.
    if [[ $(git symbolic-ref -q refs/remotes/origin/HEAD) != "$base" ]]; then
      git remote set-head origin "$branch"
    fi
  elif [[ -n "$refs" ]]; then
    echo "Cannot determine the default branch. Check origin's HEAD." >&2
    exit 1
  else
    echo "Origin has no branches. Using local HEAD."
  fi
else
  echo "No origin configured. Using local HEAD."
fi

if [[ -n "$task" ]]; then
  if ! git rev-parse --verify --quiet "$base^{commit}" >/dev/null; then
    echo "Create an initial commit before adding a worktree." >&2
    exit 1
  fi
  git worktree add --no-track -b "$task" ".claude/worktrees/$task" "$base"
  exit 0
fi

if [[ "$base" == HEAD ]]; then
  exit 0
fi
if [[ $(git symbolic-ref -q HEAD) != "refs/heads/$branch" ]] ||
   ! git rev-parse --verify --quiet HEAD >/dev/null; then
  echo "Fetched origin/$branch. Leaving this checkout unchanged."
  exit 0
fi

changes=$(git status --porcelain --untracked-files=normal --ignore-submodules=none)
target=$(git rev-parse "$base")
if [[ -n "$changes" ]]; then
  echo "Fetched origin/$branch. Leaving local changes on $branch untouched."
elif [[ $(git rev-parse HEAD) == "$target" ]]; then
  echo "$branch is current."
elif git merge-base --is-ancestor HEAD "$target"; then
  git merge --ff-only --no-autostash --no-overwrite-ignore "$target"
else
  echo "Local $branch is ahead or divergent. Leaving it unchanged."
fi
