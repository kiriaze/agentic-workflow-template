#!/usr/bin/env bash
# Check Claude and Codex edit payloads without invoking the project's actual linter.
set -euo pipefail
cd "$(dirname "$0")"
python3 - <<'PY'
import json, os, re, shutil, subprocess, tempfile
from pathlib import Path

# Isolate Git from the invoking checkout, including when run by a commit hook.
env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
with tempfile.TemporaryDirectory(prefix="hook test ") as folder:
    root = Path(folder).resolve() / "src/project"
    root.mkdir(parents=True)
    subprocess.run(["git", "init", "-q", "-b", "main"], cwd=root, env=env, check=True)
    scripts = root / ".scripts"
    scripts.mkdir()
    for script in ("auto-lint.sh", "check-branch.sh", "edit-paths.py",
                   "session-start.sh", "guard-destructive.sh"):
        shutil.copy(script, scripts)
    (root / "package.json").touch()
    (root / "src").mkdir()
    target = root / "src/test file.ts"
    target.touch()
    tools = root / "node_modules/.bin"
    tools.mkdir(parents=True)
    eslint = tools / "eslint"
    eslint.write_text('#!/bin/sh\necho "$@"\n')
    eslint.chmod(0o755)

    # Invoke the configured shell commands exactly as written. Destructive examples
    # are only JSON data supplied via stdin.
    nested = target.parent
    for config, start, edit in [("../.codex/hooks.json", "SessionStart", "apply_patch"),
                                ("../.claude/settings.json", "UserPromptSubmit", "Edit")]:
        hooks = json.loads(Path(config).read_text())["hooks"]
        if edit == "apply_patch":
            assert any(group["matcher"] == "^Bash$" for group in hooks["PreToolUse"])

        def configured(event, tool="", **inputs):
            commands = [hook["command"] for group in hooks[event]
                        if re.search(group.get("matcher", ""), tool) for hook in group["hooks"]]
            assert len(commands) == 1, commands
            payload = {"cwd": str(nested), "tool_name": tool, "tool_input": inputs}
            return subprocess.run(["sh", "-c", commands[0]], cwd=nested, env=env,
                                  input=json.dumps(payload), text=True, capture_output=True)

        # Session output is gated once per hour, so reset the fixture between clients.
        for flag in scripts.glob(".session-*"):
            flag.unlink()
        brief = configured(start)
        assert brief.returncode == 0 and "<session-start-brief>" in brief.stdout, brief
        for command in ("git reset --hard", "rm -Rf folder", "git -C folder reset --hard"):
            guard = configured("PreToolUse", "Bash", command=command)
            assert guard.returncode == 2 and "BLOCKED" in guard.stderr, guard
        # A src ancestor outside the checkout must not protect the entire repo.
        docs = ({"patch": "*** Add File: ../docs/guide.md"} if edit == "apply_patch"
                else {"file_path": "../docs/guide.md"})
        allowed = configured("PreToolUse", edit, **docs)
        assert allowed.returncode == 0, allowed
        for path in (target.name, str(target)):
            inputs = ({"patch": f"*** Update File: {path}"} if edit == "apply_patch"
                      else {"file_path": path})
            guard = configured("PreToolUse", edit, **inputs)
            assert guard.returncode == 2 and str(target) in guard.stderr, guard
            lint = configured("PostToolUse", edit, **inputs)
            assert lint.returncode == 0 and lint.stdout.strip() == f"--fix -- {target}", lint

    def run(name, payload, **extra):
        return subprocess.run(["bash", scripts / name], input=payload, cwd=root, text=True,
                              capture_output=True, env={**env, **extra})
    legacy = json.dumps({"file_path": str(target)})
    result = run("auto-lint.sh", "", CLAUDE_TOOL_INPUT=legacy)
    assert str(target) in result.stdout, result
    for inp in ({"file_path": str(target)}, {"command": ["apply_patch", "*** Update File: src/test file.ts"]}):
        payload = json.dumps({"tool_input": inp})
        assert str(target) in run("auto-lint.sh", payload).stdout
        assert run("check-branch.sh", payload).returncode == 2
    deletion = json.dumps({"tool_input": {"patch": "*** Delete File: src/test file.ts"}})
    assert run("check-branch.sh", deletion).returncode == 2
    assert not run("auto-lint.sh", deletion).stdout
    assert not run("auto-lint.sh", json.dumps({"tool_input": {"file_path": "../other.ts"}})).stdout
PY
