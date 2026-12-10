#!/usr/bin/env bash
# PreToolUse hook for Edit|Write|NotebookEdit: in a repo that follows git-flow (its CLAUDE.md or AGENTS.md has a
# `## Git profile`), files change only in the issue's own worktree, never in the main checkout, so several agents
# can work in one repo at once (git-flow skill, §1 "Branch in its own worktree").
# Reads the hook JSON on stdin; denies the tool call when the target is in the main worktree.
# Escape hatch: start the session with GIT_FLOW_MAIN_WORKTREE=1.
set -euo pipefail

[[ ${GIT_FLOW_MAIN_WORKTREE:-} == 1 ]] && exit 0

input=$(cat)
file=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
[[ -n $file ]] || exit 0
if [[ $file != /* ]]; then
    cwd=$(jq -r '.cwd // empty' <<<"$input")
    file="${cwd:-$PWD}/$file"
fi

# A new file's directory may not exist yet: check from the nearest existing ancestor.
dir=$(dirname "$file")
while [[ ! -d $dir ]]; do dir=$(dirname "$dir"); done

top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0

# A linked worktree has its own git dir; only the main one shares it with the common dir.
git_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-dir)
common_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)
[[ $git_dir == "$common_dir" ]] || exit 0

grep -qs '^## Git profile' "$top/CLAUDE.md" "$top/AGENTS.md" || exit 0

# The repo's own default branch (origin/<name>): the profile's `default-branch:`, else origin/HEAD, else origin/main,
# so the hook still denies when both lookups fail. The name lands in a command the agent is told to run, and
# origin/HEAD comes from the remote: allow only plain ref characters (git allows ; $ ` & in ref names).
# (sed exits 2 when one of the two files is missing, after printing the other's match: don't let that clear it.)
default=$({ sed -n 's/^default-branch:[[:space:]]*\([^[:space:]#]*\).*/origin\/\1/p' "$top/CLAUDE.md" \
    "$top/AGENTS.md" 2>/dev/null || true; } | head -n1)
[[ -n $default ]] || default=$(git -C "$top" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) || default=
[[ $default =~ ^origin/[A-Za-z0-9._/-]+$ ]] || default=origin/main
branch=${default#origin/}

jq -n --arg top "$top" --arg default "$default" --arg branch "$branch" '{hookSpecificOutput: {
	hookEventName: "PreToolUse",
	permissionDecision: "deny",
	permissionDecisionReason: ("This is the main checkout of " + $top + ", which stays on a clean " + $branch + ". Work in the issue branch worktree (git-flow skill, section 1): `git -C " + $top + " fetch origin && git -C " + $top + " worktree add -b <issue>-<slug> .claude/worktrees/<issue>-<slug> " + $default + "`, then EnterWorktree with that path, `mise trust` there, and edit the file under it. Read-only work stays here.")
}}'
