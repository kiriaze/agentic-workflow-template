#!/usr/bin/env bash
# guard-destructive.sh — shared PreToolUse hook for Claude Code (Bash) and Codex (Bash).
#
# Blocks destructive shell commands pending explicit per-action user approval.
# Pairs with the "Never destroy without approval" rule in AGENTS.md — the rule covers
# everything. This hook is a mistake catcher, not a security boundary.
#
# CC    (Bash):  tool_input.command — string
# Codex (Bash): tool_input.command — string or argv list
#
# Exit 2 + stderr is the blocking convention for CC PreToolUse hooks
# (exit 1 is non-blocking and would let the command run).

set -uo pipefail

IFS= read -r -d '' PY <<'PYEOF' || true
import json, os, re, shlex, sys


def commands(text):
    # Split simple shell lists and pipelines without evaluating any shell syntax.
    # Aliases, expansions and arbitrary shell programs are outside this heuristic.
    separators = ";&|()\n"
    # Strip shell comments before tokenizing so apostrophes in them cannot
    # swallow a command. Preserve quoted strings, escapes and inline hashes.
    text = re.sub(r"""('[^']*'|"(?:\\.|[^"\\])*"|\\.)|(^|[\s;&|()])#[^\n]*""",
                  r"\1\2", text)
    lexer = shlex.shlex(text, posix=True, punctuation_chars=separators)
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    words = []
    for token in lexer:
        if token and all(c in separators for c in token):
            if words:
                yield words
                words = []
        else:
            words.append(token)
    if words:
        yield words


def reason(words):
    while words and words[0] in ("if", "then", "elif", "else", "while", "until", "do", "!", "{"):
        words = words[1:]
    while words and (re.match(r"^[A-Za-z_]\w*=", words[0]) or
                     os.path.basename(words[0]) in ("sudo", "env", "command", "exec", "time", "xargs")):
        wrapper, words = os.path.basename(words[0]), words[1:]
        while words and words[0].startswith("-"):
            takes_value = wrapper == "sudo" and words[0] in ("-u", "--user", "-g", "--group")
            words = words[2 if takes_value else 1:]
    if not words:
        return
    name, args = os.path.basename(words[0]), words[1:]
    if name in ("bash", "sh", "zsh", "dash") and len(args) >= 2 and re.fullmatch("-[a-zA-Z]*c", args[0]):
        return scan(commands(args[1]))
    if name == "find":
        if "-delete" in args:
            return "find -delete"
        for index, arg in enumerate(args):
            if arg in ("-exec", "-execdir"):
                end = next((i for i in range(index + 1, len(args)) if args[i] in (";", "+")), len(args))
                label = reason(args[index + 1:end])
                if label:
                    return label
    if name == "git":
        # Global options precede the subcommand. Some consume another token.
        while args and args[0].startswith("-"):
            takes_value = args[0] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env")
            args = args[2 if takes_value else 1:]
        if not args:
            return
        action, args = args[0], args[1:]
    elif name != "rm":
        return

    options = args[:args.index("--")] if "--" in args else args
    short = "".join(a[1:] for a in options if a.startswith("-") and not a.startswith("--"))
    if name == "rm":
        if "r" in short or "R" in short or "--recursive" in options:
            return "rm with recursive delete"
        return

    force = "f" in short or "--force" in options
    delete = "d" in short or "--delete" in options
    if action == "reset" and "--hard" in options:
        return "git reset --hard"
    if action == "push":
        if force or "--mirror" in options or any(a.split("=")[0] == "--force-with-lease" for a in options):
            return "git push with force or mirror"
        if delete or any(a.startswith(("+", ":")) for a in args):
            return "git push with deletion or forced refspec"
    if action == "clean" and (force or "d" in short or "x" in short):
        return "git clean -f/-d/-x"
    if action == "branch" and ("D" in short or (force and delete)):
        return "git branch force delete"
    if action == "checkout" and (force or "--" in args or "." in args):
        return "git checkout with worktree changes"
    if action == "restore" and ("W" in short or "--worktree" in options or
                                ("S" not in short and "--staged" not in options)):
        return "git restore working files"
    if action == "stash" and args[:1] == ["clear"]:
        return "git stash clear"
    if action == "worktree" and args[:1] == ["remove"] and force:
        return "git worktree remove --force"


def scan(groups):
    for words in groups:
        label = reason(words)
        if label:
            return label


try:
    cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "")
    if isinstance(cmd, list):
        label = scan([cmd])
        cmd = " ".join(shlex.quote(arg) for arg in cmd)
    else:
        label = scan(commands(cmd))
    if label:
        print(label + "|" + cmd)
except (ValueError, AttributeError, TypeError):
    pass
PYEOF

if command -v python3 >/dev/null 2>&1; then
  RESULT=$(python3 -I -c "$PY" 2>/dev/null || true)
else
  # Degraded mode: python3 unavailable. Match the raw payload without JSON parsing
  # or quote-stripping — cruder (quoted mentions may false-positive), but a guard
  # must not fail open just because its parser is missing.
  INPUT=$(cat)
  if printf '%s' "$INPUT" | grep -qE 'rm +(-[^ ]* +)*-[^ ]*[rR]|git +(-C +[^ ]+ +)*reset +(-[^ ]+ +)*--hard|git +(-C +[^ ]+ +)*push[^|;&]*( --force(-with-lease)?| -f)|git +(-C +[^ ]+ +)*clean[^|;&]* -[^ ]*[fdx]|git +(-C +[^ ]+ +)*branch +(-[^ ]+ +)*-D'; then
    RESULT="destructive pattern, degraded grep mode — install python3 for precise matching|$INPUT"
  else
    RESULT=""
  fi
fi

[[ -z "$RESULT" ]] && exit 0

LABEL="${RESULT%%|*}"
CMD="${RESULT#*|}"

{
  echo "BLOCKED: destructive command ($LABEL) requires explicit per-action user approval."
  echo "Command attempted: $CMD"
  echo "Ask the user to approve this exact command or run it themselves. Do not retry unapproved."
} >&2
exit 2
