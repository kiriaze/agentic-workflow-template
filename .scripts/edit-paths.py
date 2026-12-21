"""Read Claude edit or Codex patch input and print paths for the shared hooks."""
import json
import os
from pathlib import Path
import re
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

for name in paths:
    path = (cwd / name).resolve()
    if "\n" in str(path):
        continue
    if lint and (root not in path.parents or not path.is_file() or path.suffix not in {".ts", ".tsx"}):
        continue
    print(path)
