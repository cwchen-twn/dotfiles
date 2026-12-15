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

. "$(dirname "${BASH_SOURCE[0]}")/main-worktree-lib.sh"

rc=0
top=$(mwl_main_top "$dir") || rc=$?
((rc == 0)) || { ((rc == 1)) && exit 0 || exit "$rc"; }

default=$(mwl_default_ref "$top")
branch=${default#origin/}

h=$(dirname "${BASH_SOURCE[0]}")/harness-log.sh
# Logged in the background, so the log never eats into this hook's timeout.
[[ ! -x $h ]] || { "$h" decision main-worktree-guard deny <<<"$input" >/dev/null 2>&1 & }
jq -n --arg top "$top" --arg default "$default" --arg branch "$branch" '{hookSpecificOutput: {
	hookEventName: "PreToolUse",
	permissionDecision: "deny",
	permissionDecisionReason: ("This is the main checkout of " + $top + ", which stays on a clean " + $branch + ". Work in the issue branch worktree (git-flow skill, section 1): `git -C " + $top + " fetch origin && git -C " + $top + " worktree add -b <issue>-<slug> .claude/worktrees/<issue>-<slug> " + $default + "`, then EnterWorktree with that path, `mise trust` there, and edit the file under it. Read-only work stays here.")
}}'
