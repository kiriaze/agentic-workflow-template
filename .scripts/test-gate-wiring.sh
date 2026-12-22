#!/usr/bin/env bash
# Prove a real pre-commit runs every workflow check and propagates a failure.
set -euo pipefail
cd "$(dirname "$0")/.."
unset $(git rev-parse --local-env-vars)
python3 - <<'PY'
import os, shutil, subprocess, tempfile
from pathlib import Path

with tempfile.TemporaryDirectory(prefix="gate fixture ") as directory:
    root = Path(directory)
    scripts = root / ".scripts"
    scripts.mkdir()
    # A downstream repository may have other hooks with real side effects.
    (root / ".git-hooks").mkdir()
    shutil.copy(".git-hooks/pre-commit", root / ".git-hooks")
    shutil.copy(".scripts/workflow-gates.sh", scripts)
    # Never execute a downstream project's commands in an empty fixture.
    project = scripts / "quality-gates.sh"
    project.write_text("#!/bin/sh\necho project >> runs\n")
    project.chmod(0o755)
    suites = ["session-start", "edit-hooks", "shell-guard", "git-hooks", "sync-main", "gate-wiring"]
    for name in suites:
        stub = scripts / f"test-{name}.sh"
        stub.write_text(f'#!/bin/sh\necho {name} >> runs\ntest "$FAIL" != {name}\n')
        stub.chmod(0o755)
    def git(*args, fail=""):
        return subprocess.run(["git", *args], cwd=root, capture_output=True, text=True,
            env=dict(os.environ, FAIL=fail))
    git("init", "-b", "fixture").check_returncode()
    (root / "code.js").touch()
    git("add", "code.js").check_returncode()
    def commit(fail):
        return git("-c", "core.hooksPath=.git-hooks", "-c", "user.name=Test",
                   "-c", "user.email=test@example.invalid", "-c", "commit.gpgSign=false",
                   "commit", "-m", "test: verify gates", fail=fail)
    ordinary = commit("edit-hooks")
    assert ordinary.returncode == 0, "app commits must skip shared self-tests"
    log = root / "runs"
    assert log.read_text().splitlines() == ["project"]
    log.write_text("")
    git("add", ".scripts/test-edit-hooks.sh").check_returncode()
    blocked = commit("edit-hooks")
    assert blocked.returncode != 0, "commit accepted a failing workflow suite"
    log = root / "runs"
    assert "edit-hooks" in log.read_text().splitlines() and "project" not in log.read_text(), blocked.stderr
    log.write_text("")
    result = commit("")
    assert result.returncode == 0, result.stderr
    assert log.read_text().splitlines() == suites + ["project"], log.read_text()
PY
