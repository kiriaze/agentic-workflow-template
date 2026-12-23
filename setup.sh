#!/usr/bin/env bash
# setup.sh: add the agent workflow to a project, or update a project that has it.
#
# Usage: ./setup.sh <project-name-or-path>
#   A bare name is created under ${AI_PROJECTS_DIR:-$HOME/Localhost}. Paths are used as given.
#
# One rule decides every file, so running this again is safe:
#   missing                                         added
#   same bytes as a published version of that file   updated
#   anything else                                   left alone and listed at the end
# Nothing is deleted. "Published" means the history of the template's default branch.
# Matching bytes cannot show why a project has them, so an exact copy counts as unedited.
set -euo pipefail

FILES=(
  AGENTS.md CLAUDE.md HANDOFF.md PRODUCT.md
  .claude/settings.json .codex/config.toml .codex/hooks.json
  .git-hooks/commit-msg .git-hooks/pre-commit .github/PULL_REQUEST_TEMPLATE.md
  .scripts/auto-lint.sh .scripts/check-branch.sh .scripts/edit-paths.py
  .scripts/guard-destructive.py .scripts/guard-destructive.sh .scripts/session-start.sh
  docs/AGENT_TASKS.md docs/agent-roster.json docs/architecture.md docs/conventions.md
  docs/environment.md docs/service-ceilings.md docs/workflow.md
  docs/plans/example-plan.md docs/plans/planning-template.md docs/tasks/.gitkeep
)
# Shipped by earlier versions. Reported so you can remove them, never deleted here.
RETIRED=(docs/multi-agent.md docs/model-tiers.md .scripts/sync-main.sh .scripts/workflow-gates.sh
  .scripts/test-edit-hooks.sh .scripts/test-gate-wiring.sh .scripts/test-git-hooks.sh
  .scripts/test-session-start.sh .scripts/test-shell-guard.sh .scripts/test-sync-main.sh)

target=${1:-}
if [[ $# != 1 || -z "$target" ]]; then
  echo "Usage: $0 <project-name-or-path>" >&2
  exit 1
fi
# A quoted "~/" reaches us unexpanded.
case "$target" in
  "~") target=$HOME ;;
  "~/"*) target="$HOME/${target#\~/}" ;;
  .|..|*/*) ;;
  *) target="${AI_PROJECTS_DIR:-$HOME/Localhost}/$target" ;;
esac

command -v python3 >/dev/null 2>&1 || { echo "Python 3 is required." >&2; exit 1; }
template=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
mkdir -p -- "$target"
cd -- "$target"
project=$(pwd -P)
if [[ "$project" == "$template" ]]; then
  echo "Refusing to install the template into itself: $project" >&2
  exit 1
fi

# An inherited GIT_DIR would point the checks below at the wrong repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
# History only counts if it belongs to the template, not to a repository around it.
published=
if [[ $(git -C "$template" rev-parse --show-toplevel 2>/dev/null) == "$template" ]]; then
  for ref in refs/remotes/origin/HEAD refs/heads/main refs/heads/master; do
    if git -C "$template" rev-parse --verify --quiet "$ref" >/dev/null; then
      published=$ref
      break
    fi
  done
fi
# True when the default branch once held exactly these bytes at this same path.
is_unedited_copy() {
  local hash
  [[ -n "$published" && -f "$1" && -s "$1" ]] || return 1
  hash=$(git hash-object --no-filters -- "$1")
  git -C "$template" log "$published" --first-parent -m --no-renames --raw --no-abbrev --format= -- "$1" |
    awk -v hash="$hash" '$4 == hash { found = 1 } END { exit !found }'
}

# A link anywhere in the path could lead outside the project.
has_link() {
  local path=$1
  while [[ "$path" != . ]]; do
    [[ ! -L "$path" ]] || return 0
    path=$(dirname -- "$path")
  done
  return 1
}

# True when installing would add or overwrite this file rather than keep the project's.
will_replace() {
  ! has_link "$1" && { [[ ! -e "$1" ]] || cmp -s -- "$template/$1" "$1" || is_unedited_copy "$1"; }
}

# Older versions ran their own test suites at commit time. Those suites fail against the current
# scripts, so a hook that still calls them would block every commit. Stop before changing anything.
legacy_call='workflow-gates\.sh|\.scripts/test-(edit-hooks|gate-wiring|git-hooks|session-start|shell-guard|sync-main)\.sh'
hook_files=(.git-hooks/pre-commit .husky/pre-commit .scripts/quality-gates.sh)
hooks_dir=$(git config --get core.hooksPath 2>/dev/null || true)
[[ -n "$hooks_dir" ]] || hooks_dir=$(git rev-parse --git-common-dir 2>/dev/null || echo .git)/hooks
[[ "$hooks_dir" == .git-hooks ]] || hook_files+=("$hooks_dir/pre-commit")
blockers=()
for file in "${hook_files[@]}"; do
  [[ -f "$file" ]] || continue
  [[ "$file" != .git-hooks/pre-commit ]] || ! will_replace "$file" || continue
  while IFS= read -r match; do
    script=$(grep -oE "$legacy_call" <<< "${match#*:}" | head -n 1)
    [[ -f ".scripts/${script##*/}" ]] && blockers+=("$file:$match")
  done < <(grep -nE "$legacy_call" "$file" | grep -vE '^[0-9]+:[[:space:]]*#' || true)
done
if [[ ${#blockers[@]} -gt 0 ]]; then
  {
    echo "STOPPED: nothing was changed. These lines run test suites from an older template version,"
    echo "which would fail after this update and block every commit:"
    printf '  %s\n' "${blockers[@]}"
    echo
    echo "To migrate:"
    echo "  1. Delete each command above, with the if/fi around it if it has one. In the template's"
    echo "     old hook that is the block starting: if [ -f \".scripts/workflow-gates.sh\" ]"
    echo "  2. Keep your own checks, such as the call to .scripts/quality-gates.sh."
    echo "  3. Commit that change, then run this command again."
  } >&2
  exit 1
fi

# The old brief ran on every message and limited itself to once an hour. The current script has no
# limit, so judge by the settings that will be in place afterwards and keep the script that fits them.
settings=()
for file in .claude/settings.json .codex/hooks.json; do
  if will_replace "$file"; then settings+=("$template/$file"); else settings+=("$file"); fi
done
# Claude Code also runs hooks from this machine's local settings. It is only ever read.
settings+=(.claude/settings.local.json)
old_brief=$(python3 -I - "${settings[@]}" <<'PY'
import json, sys
for path in sys.argv[1:]:
    try:
        with open(path) as file:
            groups = json.load(file).get("hooks", {}).get("UserPromptSubmit", [])
        if any(".scripts/session-start.sh" in hook.get("command", "")
               for group in groups for hook in group.get("hooks", [])):
            print(path)
    except FileNotFoundError:
        pass
    except (OSError, ValueError, AttributeError, TypeError):
        print(path)
PY
)

[[ -e .git ]] || git init -q

added=() updated=() kept=()
for file in "${FILES[@]}"; do
  if [[ "$file" == .scripts/session-start.sh && -n "$old_brief" ]]; then
    [[ ! -e "$file" ]] || cmp -s -- "$template/$file" "$file" || kept+=("$file")
  elif has_link "$file" || ! mkdir -p -- "$(dirname -- "$file")" 2>/dev/null; then
    kept+=("$file")
  elif [[ ! -e "$file" ]]; then
    cp -p -- "$template/$file" "$file"
    added+=("$file")
  elif cmp -s -- "$template/$file" "$file"; then
    : # Already current.
  elif is_unedited_copy "$file"; then
    cp -p -- "$template/$file" "$file"
    updated+=("$file")
  else
    kept+=("$file")
  fi
done

if ! has_link docs/decisions.md && [[ -d docs && ! -e docs/decisions.md ]]; then
  cat > docs/decisions.md <<'MD'
# Decisions

What we decided, when and why. Read this before undoing or redesigning something.
Add an entry when a choice would look odd without its reason. Newest first, a few lines
each. If a decision is reversed, mark the old entry "Replaced" and say why.

<!--
## YYYY-MM-DD: Short decision
**Why:** the problem and the evidence.
**Trade-off:** what we gave up.
**Do not:** the tempting change that would undo this.
-->

## Known issues we accept
MD
  added+=(docs/decisions.md)
fi

if [[ ! -L .gitignore ]]; then
  for rule in .claude/settings.local.json .claude/worktrees/; do
    if ! grep -Fxq -- "$rule" .gitignore 2>/dev/null; then
      [[ ! -s .gitignore || -z "$(tail -c 1 .gitignore)" ]] || echo >> .gitignore
      echo "$rule" >> .gitignore
    fi
  done
fi

# Never switch off hooks the project already uses.
hooks=$(git config --get core.hooksPath || true)
active=$(find "$(git rev-parse --git-common-dir)/hooks" \( -type f -o -type l \) ! -name '*.sample' 2>/dev/null || true)
hooks_warning=
if [[ -z "$hooks" && -z "$active" ]]; then
  git config core.hooksPath .git-hooks
elif [[ "$hooks" != .git-hooks && "$hooks" != "$project/.git-hooks" ]]; then
  hooks_warning=1
fi

show() {
  local title=$1
  shift
  [[ $# == 0 ]] || { printf '\n%s\n' "$title"; printf '  %s\n' "$@"; }
}
echo "Agent workflow installed in $project"
show "Added:" ${added[@]+"${added[@]}"}
show "Updated (you had not edited these):" ${updated[@]+"${updated[@]}"}
show "Left alone (edited in this project, or behind a link):" ${kept[@]+"${kept[@]}"}
if [[ ${#kept[@]} -gt 0 ]]; then
  echo "  To see what changed upstream: git diff --no-index -- <file> \"$template/<file>\""
  [[ -n "$published" ]] || echo "  This template copy has no default branch history, so existing files could not be updated."
fi
for file in "${RETIRED[@]}"; do
  [[ ! -e "$file" ]] || echo "No longer part of the template, remove it if unused: $file"
done
if [[ -n "$old_brief" ]]; then
  echo
  echo "WARNING: the session brief is registered on UserPromptSubmit, or a settings file is unreadable:"
  printf '%s\n' "$old_brief" | sed 's/^/  /'
  echo "Move that command to SessionStart, keep your other hooks, then run this command again."
  if [[ -e .scripts/session-start.sh ]]; then
    echo "Until then your current .scripts/session-start.sh is kept."
  else
    echo ".scripts/session-start.sh was not installed: it would run on every message."
  fi
fi

# A guard only works if the client's settings call it. Custom settings are never edited.
python3 -I - <<'PY'
import json, os, re
problems = []
for client, path, local, edits in (
        ("Claude Code", ".claude/settings.json", ".claude/settings.local.json", ("Write", "Edit")),
        ("Codex", ".codex/hooks.json", None, ("apply_patch",))):
    current = path
    try:
        with open(current) as file:
            groups = json.load(file).get("hooks", {}).get("PreToolUse", [])
        if local and os.path.exists(local):
            current = local
            with open(current) as file:
                groups = groups + json.load(file).get("hooks", {}).get("PreToolUse", [])
        for tool, guard in [(tool, "check-branch.sh") for tool in edits] + [("Bash", "guard-destructive.sh")]:
            # The whole file name must match, so "old-check-branch.sh" does not count.
            name = re.compile(r"(?<![\w.-])" + re.escape(guard) + r"(?![\w.-])")
            wired = any(name.search(hook.get("command", ""))
                        for group in groups
                        if group.get("matcher", "") in ("", "*") or re.search(group["matcher"], tool)
                        for hook in group.get("hooks", []))
            if not wired:
                problems.append(f"GUARD NOT WIRED: {client}, PreToolUse, {tool}: {guard} ({path})")
    except (OSError, ValueError, AttributeError, TypeError, re.error):
        problems.append(f"GUARD NOT VERIFIED: {client}: could not read {current}")
if problems:
    print()
    print("\n".join(problems))
    print("Add these hooks from the template's copy of the file, or confirm your own command covers them.")
    print("This checks registration only. Codex also skips hooks until you trust them with /hooks.")
PY
if [[ -n "$hooks_warning" ]]; then
  echo
  echo "WARNING: this project already has Git hooks, so the commit checks are NOT active."
  echo "Call .git-hooks/pre-commit and .git-hooks/commit-msg from your existing hooks."
fi
echo
echo "Next: review with git status and git diff, fill in AGENTS.md, then commit."
