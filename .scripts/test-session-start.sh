#!/usr/bin/env bash
# The session brief must list active registry rows and exclude completed tasks and examples.
set -euo pipefail
cd "$(dirname "$0")"
python3 - <<'PY'
from pathlib import Path
import shutil, subprocess, tempfile

with tempfile.TemporaryDirectory(prefix="project with spaces ") as folder:
    root = Path(folder)
    (root / ".scripts").mkdir()
    hook = shutil.copy("session-start.sh", root / ".scripts")
    (root / "docs").mkdir()
    (root / "docs/AGENT_TASKS.md").write_text("""## Active Tasks
| TASK-01 | First | `ready` | unassigned |
| TASK-02 | Next | `in-progress` | agent |
| TASK-03 | Last | `review` | agent |
## Completed Tasks
| TASK-04 | Past | `ready` | agent |
## Task template
**Status:** `ready` | `in-progress` | `review`
""")
    brief = subprocess.check_output(["bash", hook], text=True)
    assert all(task in brief for task in ("TASK-01", "TASK-02", "TASK-03")), brief
    assert "TASK-04" not in brief and "**Status:**" not in brief, brief
    assert subprocess.check_output(["bash", hook], text=True) == brief, "second session lost its brief"
PY
