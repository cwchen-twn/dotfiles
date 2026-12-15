#!/usr/bin/env bash
# Bash hook on PreToolUse, PostToolUse and PostToolUseFailure: in a repo that follows git-flow (its CLAUDE.md or
# AGENTS.md has a `## Git profile`), files change only in the issue's worktree. This hook parses no shell text: Pre
# snapshots the main checkout's git state, Post compares it with the snapshot's own checkout and tells the agent what
# changed (dirty files, discarded ones, a moved branch or HEAD), so it can move the change to the issue worktree. It
# never blocks or asks, and with no readable snapshot it says nothing. Reads the hook JSON on stdin.
# Known gaps: a background call (Post fires as the task starts); gitignored files; a command that cds into another
# repo's main checkout from outside the repo of the cwd; a write outside the repo of the cwd.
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
bg=$(jq -r '.tool_input.run_in_background // false' <<<"$input")

dir=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/claude-main-worktree-state-$(id -u)
snap=
[[ $id =~ ^[A-Za-z0-9_-]+$ ]] && snap=$dir/$id.json

# state <top>: the main checkout's top, branch, HEAD, status entries and the content hash of each dirty file, as JSON.
state() {
    local top=$1 branch head f k=0 n i j=0 p h
    local -a fields=() ents=() eidx=() elig=() hs=() all=()
    branch=$(git -C "$top" symbolic-ref -q --short HEAD 2>/dev/null) || branch=
    head=$(git -C "$top" rev-parse -q --verify HEAD 2>/dev/null) || head=
    git -C "$top" status --porcelain=v1 -z --untracked-files=all >"$dir/$$.status"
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
        p=${ents[i]:3} # --stdin-paths C-unquotes a line that starts with a quote
        if ((n <= 200)) && [[ $p != *$'\n'* && $p != \"* && -f $top/$p ]]; then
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
    jq -n --arg top "$top" --arg branch "$branch" --arg head "$head" --argjson n "$n" \
        '$ARGS.positional as $p | {top: $top, branch: $branch, head: $head, entries: $p[:$n], hashes: $p[$n:]}' \
        --args ${all[@]+"${all[@]}"}
}

case $event in
    PreToolUse)
        [[ -n $cwd && -n $snap ]] || exit 0
        top=$(mwl_repo_main_top "$cwd") || exit 0
        (umask 077 && mkdir -p "$dir") && chmod 700 "$dir"
        [[ -O $dir ]] || fail "$dir is not owned by this user"
        find "$dir" -type f -mtime +0 -delete # an interrupted call never reaches Post
        state "$top" >"$snap.tmp.$$"
        mv "$snap.tmp.$$" "$snap"
        ;;
    PostToolUse | PostToolUseFailure)
        [[ -n $snap && -f $snap ]] || exit 0
        [[ -O $dir ]] || fail "$dir is not owned by this user"
        old=$snap
        # A background call's Post fires as the task starts, and an unreadable snapshot is no baseline: say nothing.
        if [[ $bg == true ]] || ! jq -e '(.top | type) == "string" and (.entries | type) == "array"' "$old" >/dev/null 2>&1; then
            rm -f "$snap"
            exit 0
        fi
        top=$(jq -r .top "$old") # the snapshot's checkout, not the cwd's: a command can cd into another repo
        cur=$dir/$$.cur
        state "$top" >"$cur"
        default=$(mwl_default_ref "$top")
        # A HEAD move is a change unless it only fast-forwards to what the remote branch has (git pull --ff-only).
        ho=$(jq -r .head "$old") hn=$(jq -r .head "$cur") ob=$(jq -r .branch "$old") headmoved=false
        if [[ $ho != "$hn" ]]; then
            ref=origin/$ob
            [[ $ob =~ ^[A-Za-z0-9._/-]+$ ]] && git -C "$top" rev-parse -q --verify "$ref" >/dev/null 2>&1 || ref=$default
            headmoved=true
            if [[ -n $ho && -n $hn ]] && git -C "$top" merge-base --is-ancestor "$ho" "$hn" 2>/dev/null \
                && git -C "$top" merge-base --is-ancestor "$hn" "$ref" 2>/dev/null; then headmoved=false; fi
        fi
        report=$(jq -n --slurpfile o "$old" --slurpfile n "$cur" --arg e "$event" --arg top "$top" --arg d "${default#origin/}" \
            --argjson hm "$headmoved" '
        def list: .[:20] | map("`" + . + "`") | join(", ");
        def more: if length > 20 then " and " + ((length - 20) | tostring) + " more" else "" end;
        def br: if . == "" then "(detached)" else . end;
        $o[0] as $o | $n[0] as $n
        | [range(0; $n.entries | length) as $i | $n.entries[$i] as $e
            | (first(range(0; $o.entries | length) | select($o.entries[.] == $e)) // null) as $j
            | select($j == null or ($o.hashes[$j] != "" and $n.hashes[$i] != "" and $o.hashes[$j] != $n.hashes[$i]))
            | $e[3:]] as $paths
        | ($n.entries | map(.[3:])) as $np
        | [$o.entries[] | .[3:] | select(. as $p | $np | index([$p]) | not)] as $gone
        | ($o.branch != $n.branch) as $moved
        | select(($paths | length) > 0 or ($gone | length) > 0 or $moved or $hm)
        | {hookSpecificOutput: {hookEventName: $e, additionalContext: (
            "The Bash command changed the main checkout of " + $top + ", which stays on a clean " + $d + " (git-flow)."
            + (if $moved then " Branch: " + ($o.branch | br) + " -> " + ($n.branch | br) + "." else "" end)
            + (if $hm then " HEAD: " + $o.head[:8] + " -> " + $n.head[:8] + "." else "" end)
            + (if ($paths | length) > 0 then " Changed: " + ($paths | list) + ($paths | more) + "." else "" end)
            + (if ($gone | length) > 0 then " Discarded or committed: " + ($gone | list) + ($gone | more) + "." else "" end)
            + " Check whether your command made this change. If it did, and the user did not ask for it, move it to the"
            + " issue worktree and restore the main checkout for those paths only. Never restore or clean a file you did"
            + " not change: it may be the user'"'"'s work.")}}')
        rm -f "$cur" "$snap"
        [[ -z $report ]] || printf '%s\n' "$report"
        ;;
esac
exit 0
