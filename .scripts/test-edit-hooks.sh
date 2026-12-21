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
    (root / ".codex").mkdir()
    shutil.copy("../.codex/hooks.json", root / ".codex")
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
    outside = Path(folder).resolve()
    unrelated = outside / "unrelated"
    subprocess.run(["git", "init", "-q", unrelated], env=env, check=True)
    (unrelated / ".scripts").mkdir()
    (unrelated / "json.py").write_text("raise SystemExit(99)")
    for script in scripts.glob("*.sh"):
        (unrelated / ".scripts" / script.name).write_text("echo wrong-repo >&2; exit 99")
    for config, edit in [("../.codex/hooks.json", "apply_patch"),
                         ("../.claude/settings.json", "Edit")]:
        settings = json.loads(Path(config).read_text())
        hooks = settings["hooks"]
        client = dict(env)
        if edit == "apply_patch":
            client.pop("CLAUDE_PROJECT_DIR", None)
        else:
            client["CLAUDE_PROJECT_DIR"] = str(root)
        # Downstream projects can add matching hooks, including non-command handlers.
        for event in ("PreToolUse", "PostToolUse", "SessionStart"):
            hooks[event].insert(0, {"hooks": [{"type": "command", "command": "exit 98"},
                                              {"type": "prompt"}]})

        def configured(event, tool="", launch=nested, session=nested, **inputs):
            script = {"SessionStart": "session-start", "PostToolUse": "auto-lint",
                      "PreToolUse": "guard-destructive" if tool == "Bash" else "check-branch"}[event]
            commands = [hook["command"] for group in hooks[event]
                        for hook in group["hooks"]
                        if hook.get("type") == "command" and
                        hook["command"].endswith(f'/.scripts/{script}.sh"') and
                        re.search(group.get("matcher", ""), tool)]
            assert len(commands) == 1, (script, commands)
            payload = {"cwd": str(session), "tool_name": tool, "tool_input": inputs}
            return subprocess.run(["sh", "-c", commands[0]], cwd=launch, env=client,
                                  input=json.dumps(payload), text=True, capture_output=True)

        def change(path):
            return ({"patch": f"*** Update File: {path}"} if edit == "apply_patch"
                    else {"file_path": str(path)})

        for launch in (nested, outside, unrelated):
            brief = configured("SessionStart", launch=launch)
            assert brief.returncode == 0 and "<session-start-brief>" in brief.stdout, brief
            guard = configured("PreToolUse", "Bash", launch=launch, command="git reset --hard")
            assert guard.returncode == 2 and "BLOCKED" in guard.stderr, guard
            guard = configured("PreToolUse", edit, launch=launch, **change(target.name))
            assert guard.returncode == 2 and str(target) in guard.stderr, guard
            lint = configured("PostToolUse", edit, launch=launch, **change(target.name))
            assert lint.returncode == 0 and lint.stdout.strip() == f"--fix -- {target}", lint
        if edit == "apply_patch":
            brief = configured("SessionStart", launch=unrelated, session=outside)
            assert brief.returncode == 0 and not brief.stdout, brief
        for command in ("git reset --hard", "rm -Rf folder", "git -C folder reset --hard"):
            guard = configured("PreToolUse", "Bash", command=command)
            assert guard.returncode == 2 and "BLOCKED" in guard.stderr, guard
        # A src ancestor outside the checkout must not protect the entire repo.
        docs = ({"patch": "*** Add File: ../docs/guide.md"} if edit == "apply_patch"
                else {"file_path": "../docs/guide.md"})
        allowed = configured("PreToolUse", edit, **docs)
        assert allowed.returncode == 0, allowed
        for path in (target, root / "apps/web/src/new/index.ts", root / "SRC/new.ts"):
            guard = configured("PreToolUse", edit, **change(path))
            assert guard.returncode == 2 and str(path) in guard.stderr, guard

        def git(*args):
            subprocess.run(["git", *args], cwd=root, env=env, check=True)
        feature = outside / "feature"
        if not feature.exists():
            git("config", "core.hooksPath", "/dev/null")
            git("-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
                "-c", "commit.gpgSign=false", "commit", "-qm", "seed", "--allow-empty")
            git("worktree", "add", "-q", "-b", "feature", feature)
        assert configured("PreToolUse", edit, **change(feature / "src/new.ts")).returncode == 0
        # The script checkout can be on a feature branch while the target is protected.
        git("branch", "-m", "master")
        shutil.copytree(scripts, feature / ".scripts", dirs_exist_ok=True)
        previous = client.get("CLAUDE_PROJECT_DIR")
        if previous:
            client["CLAUDE_PROJECT_DIR"] = str(feature)
        else:
            shutil.copytree(root / ".codex", feature / ".codex")
        guard = configured("PreToolUse", edit, launch=feature, session=feature,
                           **change(root / "apps/web/src/new/index.ts"))
        assert guard.returncode == 2 and "master" in guard.stderr, guard
        if previous:
            client["CLAUDE_PROJECT_DIR"] = previous
        git("branch", "-m", "main")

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
