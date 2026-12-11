#!/usr/bin/env bash
# PreToolUse hook for Bash: a `git push` runs unasked only in the form git-flow prescribes ("Ready to push"), alone in
# its Bash call and on one line:
#     [rtk |mise exec -- ]git push [-u ]origin <branch>
# and only when <branch> is not a tag, main, master, or the repo's default or maintenance branch (`default-branch:` and
# `maintenance-branch:` in the `## Git profile` of CLAUDE.md or AGENTS.md, else origin/HEAD's branch). Any other
# git push asks: a hook "ask" prompts even when the global allow rule `git push origin *` matches.
# An allowlist, not a denylist: shell text has too many spellings for a pattern list to close (glued short flags,
# abbreviated long options, `tag v1`, `*:*`, `@`, a backslash-newline, `pushd`, push.default, push options).
# Reads the hook JSON on stdin. It fails toward ask: an unexpected error asks, never lets the push through silently.
set -euo pipefail

emit() { # emit <reason>: ask with the reason, through jq when it works
    if command -v jq >/dev/null 2>&1; then
        jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask",
            permissionDecisionReason: $r}}'
    else
        printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"push-guard: jq is missing, cannot read the command"}}'
    fi
    exit 0
}
trap 'emit "push-guard failed (line $LINENO: $BASH_COMMAND): asking instead of letting the push through"' ERR
# An exit the ERR trap doesn't see (an unset variable under set -u, as macOS's bash 3.2 gives for an empty array)
# asks too: a hook that exits non-zero lets the call through.
trap 'rc=$?; ((rc == 0)) || emit "push-guard exited with status $rc: asking instead of letting the push through"' EXIT

input=$(cat)
# Cheap early exit for every Bash call without "push" in it (before jq or git run).
[[ $input == *push* ]] || exit 0

cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ $cmd == *push* ]] || exit 0

# The prescribed form: the whole command, nothing before or after it.
re='^(rtk |mise exec -- )?git push (-u )?origin ([A-Za-z0-9._/-]+)$'
if [[ ! $cmd =~ $re ]]; then
    # Is there a git push in it at all? Segments split on ; & | ( ), backticks and newlines, words with quotes and backslashes
    # dropped: a git word, then only option words, then push. A quoted or escaped git counts only as a segment's
    # first word or after -c ('git' push, bash -c "git push"), so grep -n 'git push' file stays a plain grep.
    # Anything else is left to the permission rules.
    nl=$'\n'
    while IFS= read -r seg; do
        raw=()
        read -r -a raw <<<"$seg" || true
        ((${#raw[@]})) || continue
        w=("${raw[@]//[\"\'\\]/}")
        for ((i = 0; i < ${#w[@]}; i++)); do
            [[ ${w[i]} == git || ${w[i]} == */git ]] || continue
            [[ ${raw[i]} == "${w[i]}" ]] || ((i == 0)) || [[ ${w[i - 1]} == -c ]] || continue
            for ((j = i + 1; j < ${#w[@]}; j++)); do
                case ${w[j]} in
                    push) emit "push-guard: only \`git push [-u] origin <issue-branch>\`, alone in its Bash call, runs unasked (git-flow \"Ready to push\")" ;;
                    -C | -c) j=$((j + 1)) ;;
                    -*) ;;
                    *) break ;;
                esac
            done
        done
    done <<<"${cmd//[;&|()\`]/$nl}"
    exit 0
fi
branch=${BASH_REMATCH[3]}
# Names compare in lower case: on a case-insensitive filesystem (macOS) git resolves `head` to HEAD and `Main` to main.
lc() { tr '[:upper:]' '[:lower:]' <<<"$1"; }
lower=$(lc "$branch")

case $lower in
    main | master | head | @ | refs/* | heads/* | tags/* | remotes/* | -* | */ | *..* | *.lock)
        emit "push-guard: $branch is not an issue branch"
        ;;
esac

[[ -n $cwd && -d $cwd ]] || emit "push-guard: no working directory in the hook input: cannot tell which repo is pushed"
top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) \
    || emit "push-guard: $cwd is not in a git repo: cannot tell what is pushed"

# A configured push refspec maps the branch to another destination: ask rather than work out where it goes.
if git -C "$top" config --get-regexp '^remote\.origin\.push$' >/dev/null 2>&1; then
    emit "push-guard: remote.origin.push is set, so the push may not go to $branch"
fi
# Config that adds tags or other refs to every push.
for k in push.followTags remote.origin.mirror; do
    [[ $(git -C "$top" config --type=bool --get "$k" 2>/dev/null || true) == true ]] \
        && emit "push-guard: $k is set, so the push may carry tags or other refs"
done

rc=0
git -C "$top" show-ref --verify --quiet "refs/tags/$branch" || rc=$?
((rc == 0)) && emit "push-guard: $branch is a tag: pushing a tag may deploy"
((rc == 1)) || emit "push-guard: git show-ref failed (status $rc) for $branch"

# Protected branch names from the profile, then origin/HEAD's branch.
default=
maint=
if grep -qs '^## Git profile' "$top/CLAUDE.md" "$top/AGENTS.md"; then
    # (sed exits 2 when one of the two files is missing, after printing the other's match: don't let that clear it.)
    default=$({ sed -n 's/^default-branch:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$top/CLAUDE.md" "$top/AGENTS.md" \
        2>/dev/null || true; } | head -n1)
    maint=$({ sed -n 's/^maintenance-branch:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$top/CLAUDE.md" "$top/AGENTS.md" \
        2>/dev/null || true; } | head -n1)
fi
head=$(git -C "$top" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)
# No profile default and no origin/HEAD: the default branch is unknown, so don't guess that it's main.
[[ -n $default || -n $head ]] \
    || emit "push-guard: no default-branch: in a Git profile and no origin/HEAD (git remote set-head origin --auto): cannot tell the default branch"
for p in "$default" "$maint" "${head#origin/}"; do
    [[ -n $p && $p != none && $lower == "$(lc "$p")" ]] && emit "push-guard: $branch is a long-lived branch of this repo"
done
exit 0
