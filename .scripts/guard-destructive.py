"""Spot commands that destroy work or skip human review.

This catches mistakes. It is not a security boundary. Keep it a pattern list: when
unsure, over-match, because a false alarm costs one prompt. See docs/decisions.md.
"""
import json
import re
import sys

SHELL = r"(?:^|(?<=[\s;&|(/]))(?:ba|z|da)?sh(?=[\s<]|$)"
QUOTED = r"""'[^']*'|"(?:\\.|[^"\\])*\""""
GIT = r"(?:^|[\s/])git\s+(?:-\S+\s+(?:[^-\s]\S*\s+)?)*?"
# gh accepts its repository option before or between the subcommands.
GH_REPO = r"(?:(?:-R|--repo)(?:\s*=\s*|\s*)[^\s-]\S*\s+)*"
RISKY = [(label, re.compile(pattern, re.S)) for label, pattern in [
    ("recursive delete", r"(?:^|[\s/])rm\s(?:.*\s)?(?:-[a-zA-Z]*[rR]|--recursive)"),
    ("find -delete", r"(?:^|[\s/])find\s.*\s-delete\b"),
    ("git reset --hard", GIT + r"reset\s.*--hard"),
    ("force push or remote delete", GIT + r"push\s(?:.*\s)?(?:--force|--mirror|--delete|-[a-zA-Z]*[fd]|[+:]\S)"),
    ("git clean", GIT + r"clean\s(?:.*\s)?(?:-[a-zA-Z]*[fdxX]|--force)"),
    ("forced branch delete", GIT + r"branch\s(?:.*\s)?-[a-zA-Z]*D"),
    ("forced branch delete", GIT + r"branch(?=.*\s(?:-[a-zA-Z]*d|--delete))(?=.*\s(?:-[a-zA-Z]*f|--force))"),
    ("discard local changes", GIT + r"(?:checkout|switch)\s(?:.*\s)?(?:-[a-zA-Z]*f|--force|--discard-changes|--|\.)(?:\s|$)"),
    ("discard local changes", GIT + r"restore(?=\s)(?:(?!.*\s(?:--staged|-S)\b)|.*\s(?:--worktree|-\w*W))"),
    ("git stash clear", GIT + r"stash\s+clear"),
    ("forced worktree removal", GIT + r"worktree\s+remove\s(?:.*\s)?(?:-f|--force)"),
    ("skipped commit checks", GIT + r"(?:commit\s(?:.*\s)?-n(?:\s|$)|\w+\s(?:.*\s)?--no-verify)"),
    ("merge or repository delete", r"(?:^|\s)gh\s+" + GH_REPO + r"(?:pr\s+" + GH_REPO + r"merge|repo\s+" + GH_REPO + r"delete)"),
]]


def heredoc(match):
    # A body is only text unless a shell reads it.
    first_line, body = match["before"] + match["after"], match["body"]
    return first_line + "\n" + (body if re.search(SHELL, first_line) else "")


def unquote(match):
    # Single words keep their meaning. Longer quoted text is a message or a path.
    text = match[0]
    if text[0] == "#":
        return ""
    if text[0] == "\\":
        return text
    return "QUOTED" if re.search(r"\s", text) else text[1:-1]


def find_risk(text):
    text = text.replace("\\\n", " ")
    text = re.sub(r"(?P<before>[^\n]*)<<-?\s*(['\"]?)(?P<end>\w+)\2(?P<after>[^\n]*)\n"
                  r"(?P<body>.*?)(?:^\s*(?P=end)\b|\Z)", heredoc, text, flags=re.S | re.M)
    # Expose the script given to "bash -c" or "eval".
    text = re.sub(rf"(?:{SHELL}\s+(?:-\S+\s+)*?-[a-zA-Z]*c|(?:^|(?<=[\s;&|(]))eval)\s+({QUOTED})",
                  lambda match: "\n" + match[1][1:-1] + "\n", text)
    text = re.sub(rf"\\.|{QUOTED}|(?<![^\s;&|()])#[^\n]*", unquote, text)
    for command in re.split(r"[;&|()`\n]", text):
        command = re.sub(r"\bgit\s+(?:-C\s+\S+\s+)?rm\b", "", command.strip())
        if re.match(r"(?:echo|printf|grep|rg)\s", command):
            continue
        for label, pattern in RISKY:
            if pattern.search(command):
                return label


command = json.load(sys.stdin)["tool_input"]["command"]
if isinstance(command, list):
    script = len(command) > 2 and re.search(SHELL, command[0]) and re.fullmatch(r"-\w*c", command[1])
    # Requote arguments so a commit message stays a message.
    risk = find_risk(command[2] if script else " ".join(json.dumps(part) for part in command))
else:
    risk = find_risk(command)

if risk:
    reason = f"{risk} needs the user's explicit approval: {command}"
    if sys.argv[1:] != ["ask"]:
        sys.exit(f"BLOCKED: {reason}\nAsk the user to run it themselves. Do not work around this.")
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                      "permissionDecision": "ask", "permissionDecisionReason": reason}}))
