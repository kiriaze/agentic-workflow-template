#!/usr/bin/env bash
# SessionStart runs independently for each Claude Code or Codex session.
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ── Output brief ───────────────────────────────────────────────────────────────
echo "<session-start-brief>"
echo ""

echo "## HANDOFF.md"
if [[ -f "$PROJECT_ROOT/HANDOFF.md" ]]; then
  cat "$PROJECT_ROOT/HANDOFF.md"
else
  echo "(HANDOFF.md not found — treat this as a fresh session)"
fi

echo ""
echo "## Active AGENT_TASKS"
if [[ -f "$PROJECT_ROOT/docs/AGENT_TASKS.md" ]]; then
  ACTIVE=$(awk -F '|' '
    /^## Active Tasks[[:space:]]*$/ { active=1; next }
    /^## / { active=0 }
    active && $2 ~ /TASK-/ {
      row=$0
      gsub(/[`[:space:]]/, "", $4)
      if ($4 ~ /^(ready|in-progress|review)$/) print row
    }
  ' "$PROJECT_ROOT/docs/AGENT_TASKS.md")
  if [[ -n "$ACTIVE" ]]; then
    echo "$ACTIVE"
  else
    echo "(no active tasks)"
  fi
else
  echo "(docs/AGENT_TASKS.md not found)"
fi

echo ""
echo "## Roster freshness"
ROSTER="$PROJECT_ROOT/docs/agent-roster.json"
if [[ -f "$ROSTER" ]]; then
  python3 -c "
import json, datetime, sys
try:
    data = json.load(open(sys.argv[1]))
    lv = data.get('last_verified')
    if not lv:
        print('(agent-roster.json has no last_verified field — add one and verify model IDs)')
        sys.exit()
    age = (datetime.date.today() - datetime.date.fromisoformat(lv)).days
    if age > 60:
        print(f'WARNING: agent-roster.json last verified {age} days ago ({lv}). Ask the human to reconfirm model IDs, then update last_verified.')
    else:
        print(f'(roster verified {age} days ago — OK)')
except Exception:
    print('(could not read agent-roster.json freshness)')
" "$ROSTER" 2>/dev/null || echo "(could not read agent-roster.json freshness)"
else
  echo "(docs/agent-roster.json not found)"
fi

echo ""
echo "</session-start-brief>"
