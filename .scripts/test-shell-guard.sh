#!/usr/bin/env bash
# Command examples are inert JSON values. Only the hook itself is executed.
set -euo pipefail
cd "$(dirname "$0")"
python3 - <<'PY'
import json, os, shutil, subprocess, tempfile
from pathlib import Path

blocked = [
    "if true; then git reset --hard; fi", "if true; then rm -rf build; fi",
    "while true; do git stash clear; done",
    "git reset HEAD~1 --hard", "git push origin +main", "git push -uf",
    "git push --mirror", "git push origin --delete main", "git push -d origin main",
    "git push origin :main", "git -c k=v reset --hard", "git checkout -- .",
    "git restore .", "git stash clear", "git branch --delete --force old",
    "git branch -fd old", "git worktree remove --force path", "rm x -rf",
    "find . -delete", "rm --recursive x", "sudo /bin/rm -Rf x",
    "git -C 'two words' push origin --force-with-lease=main",
    "git clean -fdx", "git branch -D old", "git push --force",
    "echo hello&&git reset --hard", "git status\nrm -r x",
    ["git", "reset", "--hard"], ["bash", "-lc", "git reset --hard"],
]
allowed = [
    "rm --force one-file.txt", "rm -f x", "rm -- -rf", "git reset HEAD~1",
    "git push -u origin main", "git branch -d old", "git checkout main",
    "git restore --staged .", "git worktree remove path", "find . -print",
    "echo 'rm -rf x'", 'git commit -m "git reset --hard"',
    "git push origin main && echo --force", "git clean -n",
    ["git", "commit", "-m", "fix: git reset --hard"],
]
failures = []

def check(command, expected, env=None):
    result = subprocess.run(["/bin/bash", "guard-destructive.sh"], env=env,
                            input=json.dumps({"tool_input": {"command": command}}),
                            text=True, capture_output=True)
    if result.returncode != expected or (expected == 2 and "BLOCKED" not in result.stderr):
        failures.append(f"{command!r}: expected {expected}, got {result.returncode} {result.stderr}")

for command in blocked:
    check(command, 2)
for command in allowed:
    check(command, 0)
with tempfile.TemporaryDirectory() as folder:
    for name in ("cat", "grep"):
        Path(folder, name).symlink_to(shutil.which(name))
    for command in ("git reset --hard", "rm -rf x", "git push --force"):
        check(command, 2, dict(os.environ, PATH=folder))
if failures:
    raise SystemExit("\n".join(failures))
print("Shell guard fixtures passed")
PY
