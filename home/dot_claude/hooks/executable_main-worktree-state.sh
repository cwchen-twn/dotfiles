#!/usr/bin/env bash
# Bash hook on PreToolUse, PostToolUse and PostToolUseFailure: in a repo that follows git-flow (its CLAUDE.md or
# AGENTS.md has a `## Git profile`), files change only in the issue's worktree. This hook parses no shell text: Pre
# snapshots the main checkout's git state, Post compares it and tells the agent what changed, so it can move the
# change to the issue worktree. It never blocks or asks. Reads the hook JSON on stdin.
# Escape hatch: start the session with GIT_FLOW_MAIN_WORKTREE=1.
set -Eeuo pipefail

[[ ${GIT_FLOW_MAIN_WORKTREE:-} == 1 ]] && exit 0
export GIT_OPTIONAL_LOCKS=0 # never take the index lock from under a concurrent git command

event=
# An internal error is reported by Post (never silent) and ignored by Pre; both exit 0 so the call goes on.
# shellcheck disable=SC2329 # called from the traps
fail() {
    trap - ERR EXIT
    case $event in
        PostToolUse | PostToolUseFailure)
            jq -n --arg e "$event" --arg m "main-worktree-state check failed ($1): the main checkout was not compared" \
                '{hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}' || true
            ;;
    esac
    exit 0
}
trap 'fail "line $LINENO: $BASH_COMMAND"' ERR
# shellcheck disable=SC2329 # called from the trap
on_exit() {
    local rc=$?
    ((rc == 0)) || fail "exit status $rc"
}
trap on_exit EXIT

. "$(dirname "${BASH_SOURCE[0]}")/main-worktree-lib.sh"

input=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$input")
id=$(jq -r '.tool_use_id // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ -n $cwd ]] || exit 0
top=$(mwl_repo_main_top "$cwd") || exit 0

dir=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/claude-main-worktree-state
(umask 077 && mkdir -p "$dir") && chmod 700 "$dir"
snap=
[[ $id =~ ^[A-Za-z0-9_-]+$ ]] && snap=$dir/$id.json

# state: the main checkout's top, branch, status entries and the content hash of each dirty file, as JSON.
state() {
    local branch f k=0 n i j=0 p h
    local -a fields=() ents=() eidx=() elig=() hs=() all=()
    branch=$(git -C "$top" symbolic-ref -q --short HEAD 2>/dev/null) || branch=
    git -C "$top" status --porcelain=v1 -z --untracked-files=normal >"$dir/$$.status"
    while IFS= read -r -d '' f; do fields+=("$f"); done <"$dir/$$.status"
    rm -f "$dir/$$.status"
    while ((k < ${#fields[@]})); do # a rename or copy entry is followed by its origin path
        f=${fields[k]}
        ents+=("$f")
        case ${f:0:1} in R | C) k=$((k + 1)) ;; esac
        k=$((k + 1))
    done
    n=${#ents[@]}
    for ((i = 0; i < n; i++)); do
        hs+=("")
        p=${ents[i]:3}
        if ((n <= 200)) && [[ $p != *$'\n'* && -f $top/$p ]]; then
            eidx+=("$i")
            elig+=("$p")
        fi
    done
    if ((${#elig[@]})); then
        while IFS= read -r h; do
            hs[eidx[j]]=$h
            j=$((j + 1))
        done < <(printf '%s\n' "${elig[@]}" | git -C "$top" hash-object --stdin-paths)
        ((j == ${#elig[@]})) || { echo "hash-object returned $j of ${#elig[@]} hashes" >&2 && return 1; }
    fi
    if ((n)); then all=("${ents[@]}" "${hs[@]}"); fi
    jq -n --arg top "$top" --arg branch "$branch" --argjson n "$n" \
        '$ARGS.positional as $p | {top: $top, branch: $branch, entries: $p[:$n], hashes: $p[$n:]}' \
        --args ${all[@]+"${all[@]}"}
}

case $event in
    PreToolUse)
        find "$dir" -type f -mtime +0 -delete # an interrupted call never reaches Post
        [[ -n $snap ]] || exit 0
        state >"$snap"
        ;;
    PostToolUse | PostToolUseFailure)
        default=$(mwl_default_ref "$top")
        cur=$dir/$$.cur
        state >"$cur"
        if [[ -n $snap && -f $snap ]]; then
            old=$snap
        else # no snapshot: compare with a clean main checkout on the default branch
            old=$dir/$$.old
            jq -n --arg b "${default#origin/}" '{branch: $b, entries: [], hashes: []}' >"$old"
        fi
        report=$(jq -n --slurpfile o "$old" --slurpfile n "$cur" --arg e "$event" --arg top "$top" --arg d "${default#origin/}" '
        $o[0] as $o | $n[0] as $n
        | [range(0; $n.entries | length) as $i | $n.entries[$i] as $e
            | (first(range(0; $o.entries | length) | select($o.entries[.] == $e)) // null) as $j
            | select($j == null or ($o.hashes[$j] != "" and $n.hashes[$i] != "" and $o.hashes[$j] != $n.hashes[$i]))
            | $e[3:]] as $paths
        | ($o.branch != $n.branch) as $moved
        | select(($paths | length) > 0 or $moved)
        | {hookSpecificOutput: {hookEventName: $e, additionalContext: (
            "The Bash command changed the main checkout of " + $top + ", which stays on a clean " + $d + " (git-flow)."
            + (if $moved then " Branch: " + ($o.branch | if . == "" then "(detached)" else . end) + " -> "
                + ($n.branch | if . == "" then "(detached)" else . end) + "." else "" end)
            + (if ($paths | length) > 0 then " Changed: " + ($paths[:20] | map("`" + . + "`") | join(", "))
                + (if ($paths | length) > 20 then " and " + (($paths | length) - 20 | tostring) + " more" else "" end) + "." else "" end)
            + " Unless the user asked for this, move the change to the issue worktree and restore the main checkout"
            + " (`git -C " + $top + " restore`/`clean`, `git -C " + $top + " switch " + $d + "`); work there from now on.")}}')
        rm -f "$cur" "$dir/$$.old"
        [[ -z $snap ]] || rm -f "$snap"
        [[ -z $report ]] || printf '%s\n' "$report"
        ;;
esac
exit 0
