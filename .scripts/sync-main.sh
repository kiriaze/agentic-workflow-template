#!/usr/bin/env bash
# Run manually at session start. Never switch branches or integrate into a task.
set -euo pipefail
git fetch origin +refs/heads/main:refs/remotes/origin/main
if [[ $(git symbolic-ref -q HEAD) != refs/heads/main ]]; then
  echo "Fetched origin/main. Leaving this checkout unchanged."
  exit 0
fi

changes=$(git status --porcelain --untracked-files=normal --ignore-submodules=none)
target=$(git rev-parse refs/remotes/origin/main)
if [[ -n "$changes" ]]; then
  echo "Fetched origin/main. Leaving local changes on main untouched."
elif [[ $(git rev-parse HEAD) == "$target" ]]; then
  echo "main is current."
elif git merge-base --is-ancestor HEAD "$target"; then
  git merge --ff-only --no-autostash --no-overwrite-ignore "$target"
else
  echo "Local main is ahead or divergent. Leaving it unchanged."
fi
