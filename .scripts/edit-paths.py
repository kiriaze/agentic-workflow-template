"""Read Claude edit or Codex patch input to protect branches or select lint paths."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
lint = sys.argv[1] == "lint"
payload = json.loads(sys.stdin.read() or os.getenv("CLAUDE_TOOL_INPUT") or "{}")
cwd = root / (payload.get("cwd") or ".")
tool = payload.get("tool_input", payload)
patch = tool.get("patch") or tool.get("input") or tool.get("command", "")
if isinstance(patch, list):
    patch = "\n".join(patch)

paths = [tool["file_path"]] if tool.get("file_path") else []
for operation, name in re.findall(r"^\*\*\* (Update File|Add File|Delete File|Move to): (.+)$", patch, re.M):
    if operation != "Delete File" or not lint:
        paths.append(name)


def git(directory, *args):
    result = subprocess.run(["git", "-C", directory, *args], capture_output=True, text=True)
    return result.stdout.rstrip("\n") if result.returncode == 0 else ""


def check_branch(path):
    # New files may have several missing parents. Resolve the actual target
    # checkout, which can differ from the worktree that supplied this hook.
    directory = next(parent for parent in path.parents if parent.is_dir())
    checkout = git(directory, "rev-parse", "--show-toplevel")
    if not checkout:
        return
    folders = path.relative_to(Path(checkout).resolve()).parts[:-1]
    if not any(part.casefold() == "src" for part in folders):
        return
    branch = git(checkout, "branch", "--show-current")
    default = git(checkout, "symbolic-ref", "-q", "refs/remotes/origin/HEAD")
    if branch in {"main", "master"} or default == f"refs/remotes/origin/{branch}":
        sys.exit(f"BLOCKED: Cannot write to src/ directly on '{branch}'.\n"
                 "Create a feature branch before modifying source files:\n"
                 "  git worktree add --no-track -b feat/task-name .claude/worktrees/feat/task-name origin/HEAD\n"
                 f"File attempted: {path}")


for name in paths:
    path = (cwd / name).resolve()
    if not lint:
        check_branch(path)
    elif ("\n" not in str(path) and root in path.parents and path.is_file()
          and path.suffix in {".ts", ".tsx"}):
        print(path)
