#!/usr/bin/env bash
# The installer must never lose project work. Uses disposable templates and projects.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
install() { bash "$template/setup.sh" "$1" > "$tmp/log" 2>&1 || { cat "$tmp/log"; fail "setup.sh $1"; }; }

template="$tmp/template"
git init -q "$template"
git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' file; do
  [[ -f "$file" ]] || continue
  mkdir -p "$template/$(dirname "$file")"
  cp -p "$file" "$template/$file"
done
git -C "$template" add -A
git -C "$template" commit -qm "version one"
mkdir -p "$template/.claude/worktrees/other"
echo '{}' > "$template/.claude/settings.local.json"

# Fresh project, including a path with spaces.
app="$tmp/my app"
install "$app"
cd "$app"
[[ $(git config core.hooksPath) == .git-hooks ]] || fail "hooks not active"
[[ ! -e .claude/settings.local.json && ! -e .claude/worktrees && ! -e .github/workflows &&
   ! -e tests && ! -e .scripts/quality-gates.sh ]] || fail "template-only files leaked"
git check-ignore -q .claude/worktrees/x/file || fail "worktrees not ignored"
git check-ignore -q .claude/settings.local.json || fail "local settings not ignored"
grep -q "Known issues we accept" docs/decisions.md || fail "no decision log"
if cmp -s docs/decisions.md "$template/docs/decisions.md"; then fail "template decisions leaked"; fi
bash .scripts/session-start.sh > "$tmp/brief"
grep -q '<session-start-brief>' "$tmp/brief" || fail "no brief"
git add -A
git commit -qm "chore: initial scaffold" || fail "first commit blocked"
install "$app"
[[ -z $(git status --porcelain) ]] || fail "second run changed something"

# Update: edited files stay, unedited files move forward.
echo '| TASK-042 | Live work | ready | me |' >> docs/AGENT_TASKS.md
echo '{"permissions":{"deny":["Read(.env)"]}}' > .claude/settings.json
echo 'my rules' >> AGENTS.md
printf '#!/bin/sh\nexit 0\n' > .scripts/quality-gates.sh
echo mine > .scripts/auto-lint.sh
: > docs/environment.md
echo outside > "$tmp/outside"
ln -sf "$tmp/outside" PRODUCT.md
cp -R . "$tmp/before"
for file in AGENTS.md .claude/settings.json .scripts/auto-lint.sh .scripts/check-branch.sh \
            docs/AGENT_TASKS.md docs/workflow.md docs/environment.md PRODUCT.md; do
  echo "# version two" >> "$template/$file"
done
git -C "$template" commit -qam "version two"
install "$app"
for file in AGENTS.md .claude/settings.json .scripts/auto-lint.sh docs/AGENT_TASKS.md docs/environment.md; do
  cmp -s "$file" "$tmp/before/$file" || fail "overwrote edited $file"
  grep -Fq "  $file" "$tmp/log" || fail "did not report $file"
done
cmp -s .scripts/quality-gates.sh "$tmp/before/.scripts/quality-gates.sh" || fail "touched project gate"
[[ $(cat "$tmp/outside") == outside && -L PRODUCT.md ]] || fail "wrote through a link"
for file in .scripts/check-branch.sh docs/workflow.md; do
  cmp -s "$file" "$template/$file" || fail "did not update unedited $file"
done
[[ -x .scripts/check-branch.sh ]] || fail "lost executable bit"

# A linked folder must not send writes outside the project.
mkdir "$tmp/linked" "$tmp/elsewhere"
ln -s "$tmp/elsewhere" "$tmp/linked/docs"
install "$tmp/linked"
[[ -z $(ls -A "$tmp/elsewhere") ]] || fail "wrote through a linked folder"

# History around an exported template copy says nothing about the template.
git clone -q "$app" "$tmp/nested"
git -C "$template" checkout-index -a --prefix="$tmp/nested/vendor/"
echo project > "$tmp/nested/docs/workflow.md"
git -C "$tmp/nested" add docs
git -C "$tmp/nested" commit -qm "docs: customize"
(template="$tmp/nested/vendor"; install "$tmp/nested")
[[ $(cat "$tmp/nested/docs/workflow.md") == project ]] || fail "outer repository history was trusted"

# Only a published version of the same path proves a file is unedited.
git -C "$template" branch -M main
git init -q "$tmp/paths"
mkdir -p "$tmp/paths/docs"
cp "$template/docs/architecture.md" "$tmp/paths/docs/environment.md"
git -C "$template" checkout -qb unpublished
echo "unpublished workflow" > "$template/docs/workflow.md"
git -C "$template" commit -qam "unpublished"
cp "$template/docs/workflow.md" "$tmp/paths/docs/workflow.md"
git -C "$template" checkout -q main
install "$tmp/paths"
cmp -s "$tmp/paths/docs/environment.md" "$template/docs/architecture.md" || fail "replaced content from another path"
[[ $(cat "$tmp/paths/docs/workflow.md") == "unpublished workflow" ]] || fail "replaced content from an unpublished branch"
git clone -q --depth 1 "file://$template" "$tmp/shallow"
git init -q "$tmp/old"
mkdir -p "$tmp/old/docs"
git -C "$template" show main~1:docs/workflow.md > "$tmp/old/docs/workflow.md"
(template="$tmp/shallow"; install "$tmp/old")
git -C "$template" show main~1:docs/workflow.md | cmp -s - "$tmp/old/docs/workflow.md" || fail "updated without history"
install "$tmp/old"
cmp -s "$tmp/old/docs/workflow.md" "$template/docs/workflow.md" || fail "did not update a published version"

# A retained hook that runs the old suites would block every commit, so stop first.
legacy="$tmp/legacy"
install "$legacy"
mkdir -p "$legacy/.scripts"
printf '#!/bin/sh\nexit 1\n' > "$legacy/.scripts/workflow-gates.sh"
printf '#!/bin/sh\necho ran > custom-ran\n' > "$legacy/custom-check.sh"
cat > "$legacy/.git-hooks/pre-commit" <<'HOOK'
#!/bin/sh
sh custom-check.sh || exit 1
# .scripts/workflow-gates.sh in a comment is harmless
if [ -f ".scripts/workflow-gates.sh" ]; then
  bash .scripts/workflow-gates.sh || exit 1
fi
HOOK
rm "$legacy/.scripts/guard-destructive.py"
git -C "$legacy" add -A
git -C "$legacy" -c core.hooksPath=/dev/null commit -qm "chore: legacy"
cp -R "$legacy" "$tmp/legacy-before"
if bash "$template/setup.sh" "$legacy" > "$tmp/log" 2>&1; then fail "installed over a legacy hook"; fi
diff -r "$legacy" "$tmp/legacy-before" || fail "changed the project before stopping"
grep -q '.git-hooks/pre-commit:5:' "$tmp/log" || fail "no line to remove"
if grep -q '.git-hooks/pre-commit:3:' "$tmp/log"; then fail "flagged a comment"; fi
printf '#!/bin/sh\nsh custom-check.sh || exit 1\n' > "$legacy/.git-hooks/pre-commit"
install "$legacy"
git -C "$legacy" add -A
git -C "$legacy" commit -qm "chore: update workflow" || fail "commit blocked after migration"
[[ -f "$legacy/custom-ran" ]] || fail "custom check no longer runs"

# Earlier cases appended text to the template's settings. Restore valid JSON.
cp "$root/.claude/settings.json" "$template/.claude/settings.json"
git -C "$template" commit -qm "restore settings" .claude/settings.json

# A project still running the brief on every message keeps its throttled script.
older="$tmp/older"
mkdir -p "$older/.claude" "$older/.scripts"
git -C "$template" show HEAD:.scripts/session-start.sh > "$older/.scripts/session-start.sh"
echo '# hourly throttle' >> "$older/.scripts/session-start.sh"
git -C "$template" show HEAD:.scripts/session-start.sh > "$tmp/brief-now"
cp "$older/.scripts/session-start.sh" "$template/.scripts/session-start.sh"
git -C "$template" commit -qm "published throttled brief" .scripts/session-start.sh
cp "$tmp/brief-now" "$template/.scripts/session-start.sh"
git -C "$template" commit -qm "published current brief" .scripts/session-start.sh
cat > "$older/.claude/settings.json" <<'JSON'
{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"echo unrelated"}]}],
 "UserPromptSubmit":[{"hooks":[{"type":"command","command":"bash .scripts/session-start.sh"}]}]}}
JSON
cp "$older/.scripts/session-start.sh" "$tmp/throttled"
install "$older"
cmp -s "$older/.scripts/session-start.sh" "$tmp/throttled" || fail "removed the brief throttle"
grep -q "Move that command to SessionStart" "$tmp/log" || fail "no brief migration advice"
rm "$older/.scripts/session-start.sh"
install "$older"
[[ ! -e "$older/.scripts/session-start.sh" ]] || fail "installed an unthrottled brief on every message"
grep -q "Move that command to SessionStart" "$tmp/log" || fail "missing brief not flagged"

# Each guard a client does not call is named, without touching custom settings.
wired="$tmp/wired"
install "$wired"
if grep -q "GUARD NOT WIRED" "$tmp/log"; then fail "false guard warning"; fi
for case in ".claude/settings.json|check-branch|Claude Code|Write" \
            ".claude/settings.json|guard-destructive|Claude Code|Bash" \
            ".codex/hooks.json|check-branch|Codex|apply_patch" \
            ".codex/hooks.json|guard-destructive|Codex|Bash"; do
  IFS='|' read -r config guard client tool <<< "$case"
  cp "$wired/$config" "$tmp/config"
  sed "s/$guard\.sh/my-own.sh/" "$tmp/config" > "$wired/$config"
  cp "$wired/$config" "$tmp/custom"
  install "$wired"
  grep -q "GUARD NOT WIRED: $client, PreToolUse, $tool: $guard.sh" "$tmp/log" || fail "no warning: $case"
  [[ $(grep -c "GUARD NOT WIRED" "$tmp/log") == $([[ $tool == Write ]] && echo 2 || echo 1) ]] ||
    fail "extra warnings: $case"
  cmp -s "$wired/$config" "$tmp/custom" || fail "changed custom settings"
  cp "$tmp/config" "$wired/$config"
done
echo 'not json' > "$wired/.claude/settings.json"
install "$wired"
grep -q "GUARD NOT VERIFIED: Claude Code" "$tmp/log" || fail "unreadable settings passed"

# Existing Git hooks keep working.
git init -q "$tmp/husky"
git -C "$tmp/husky" config core.hooksPath .husky
install "$tmp/husky"
[[ $(git -C "$tmp/husky" config core.hooksPath) == .husky ]] || fail "replaced project hooks"
grep -q "NOT active" "$tmp/log" || fail "no hook warning"
if bash "$template/setup.sh" "$template" 2>/dev/null; then fail "installed into itself"; fi
echo "Installer: fresh, repeat, update, links, no history and existing hooks passed"
