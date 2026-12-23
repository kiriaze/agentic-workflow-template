#!/usr/bin/env bash
# Command examples are inert JSON values. Only the hook itself is executed.
set -euo pipefail
cd "$(dirname "$0")/../.scripts"
python3 - <<'PY'
import json, os, shutil, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

risky = [
    # Wrappers, substitutions and stray quotes must not hide a command.
    "rm -rf src", "rm x -rf", "rm --recursive x", "sudo /bin/rm -Rf x", "env -u FOO rm -rf src",
    "timeout 5 rm -rf src", "nohup rm -rf src", "echo `rm -rf src`", "echo $(rm -rf src)",
    'echo "a; git reset --hard', "cat > n.md <<'EOF'\ndon't\nEOF\nrm -rf src; echo 'x'",
    "bash <<'EOF'\nrm -rf src\nEOF", "bash -c 'rm -rf x'", "eval 'rm -rf x'", ["bash", "-lc", "rm -rf x"],
    "if true; then rm -rf build; fi", "f() { rm -rf src; }; f", "echo ok # don't fail\nrm -rf build",
    "ls | xargs rm -rf", "rm \\\n  -rf src", 'rm -rf "$DIR"', "find . -delete", "find . -exec rm -rf {} +",
    "git reset --hard # don't keep", "git reset HEAD~1 --hard", "git -c k=v reset --hard",
    "git -C 'two words' push origin --force-with-lease=main", "git --git-dir x reset --hard",
    "git push --force", "git push -uf", "git push --mirror", "git push origin +main", "git push origin '+main'",
    "git push origin :main", "git push origin --delete main", "git push -d origin main",
    "git clean -fdx", "git branch -D old", "git branch -fd old", "git branch --delete --force old",
    "git checkout -- .", "git checkout .", "git checkout -f", "git checkout HEAD~1 -- a.ts",
    "git switch --discard-changes main", "git restore .", "git restore --staged --worktree .",
    "git stash clear", "git worktree remove --force path", "echo hello&&git reset --hard",
    ["git", "reset", "--hard"],
    # Steps the workflow reserves for a human.
    "gh -R o/r pr merge 1", "gh --repo=o/r pr merge 1", "gh pr -R o/r merge 1", "gh -Ro/r repo delete x",
    "gh pr merge 5 --squash", "gh repo delete x --yes", "git commit --no-verify -m x", "git commit -n -m x",
]
safe = [
    "rm -f x", "rm --force one-file.txt", "git rm -r --cached docs", "git reset HEAD~1",
    "git push -u origin main", "git push --follow-tags", "git branch -d old", "git checkout main",
    "git checkout -b feat/x", "git restore --staged .", "git worktree remove path", "git stash list",
    "find . -print", "echo 'rm -rf x'", "echo rm -rf x", "grep -rn 'git reset --hard' .",
    'git commit -m "git reset --hard"', "echo '#'; echo 'rm -rf x'", "echo ok # don't run git reset --hard",
    "cat > n.md <<'EOF'\nrm -rf build\nEOF", "cat > x.sh <<'EOF'\nrm -rf build\nEOF",
    "git commit -m \"$(cat <<'EOF'\nfix: don't git reset --hard\nEOF\n)\"",
    "git push origin main && echo --force", "gh pr view 5", "gh -R o/r pr view 1", "gh -R o/r pr list --search merge", "docker run --rm -it image",
    ["git", "commit", "-m", "fix: git reset --hard"],
]
hook = Path("guard-destructive.sh").resolve()

def run(command, *mode, raw=None, **options):
    payload = raw if raw is not None else json.dumps({"tool_input": {"command": command}})
    return subprocess.run(["/bin/bash", hook, *mode], input=payload, text=True, capture_output=True, **options)

def problem(case):
    command, wanted = case
    block, ask = run(command), run(command, "ask")
    blocked = block.returncode == 2 and "BLOCKED" in block.stderr
    asked = ask.returncode == 0 and '"permissionDecision": "ask"' in ask.stdout
    quiet = block.returncode == ask.returncode == 0 and not ask.stdout
    if (blocked and asked) if wanted else quiet:
        return None
    return f"{'missed' if wanted else 'false alarm'}: {command!r} {block.stderr}"

with ThreadPoolExecutor(4) as pool:
    failures = [p for p in pool.map(problem, [(c, True) for c in risky] + [(c, False) for c in safe]) if p]
with tempfile.TemporaryDirectory() as folder:
    # Unreadable input, a planted module or a missing interpreter must never let a command through.
    Path(folder, "json.py").write_text("raise ImportError")
    if run("git stash clear", cwd=folder).returncode != 2:
        failures.append("project module shadowed the guard's imports")
    if run("", raw="not json").returncode != 2:
        failures.append("unreadable input was allowed")
    Path(folder, "dirname").symlink_to(shutil.which("dirname"))
    if run("ls", "ask", env=dict(os.environ, PATH=folder)).returncode != 2:
        failures.append("missing python3 was allowed")
if failures:
    raise SystemExit("\n".join(failures))
print(f"Shell guard: {len(risky)} risky and {len(safe)} safe commands correct in both modes")
PY
