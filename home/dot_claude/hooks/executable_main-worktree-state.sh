#!/usr/bin/env bash
# Bash hook on PreToolUse, PostToolUse and PostToolUseFailure: in a repo that follows git-flow (its CLAUDE.md or
# AGENTS.md has a `## Git profile`), files change only in the issue's worktree. This hook parses no shell text: Pre
# snapshots the main checkout's git state, Post compares it with the snapshot's own checkout and tells the agent what
# changed (dirty files, discarded ones, a moved branch or HEAD), so it can move the change to the issue worktree. It
# never blocks or asks. A missing snapshot (cwd outside a profiled repo, an id that fails the allowlist) is the
# not-applicable case and says nothing; a failure of Pre once the repo applies leaves an error marker, and Post reports
# it (like an unreadable snapshot) as a failed check. Reads the hook JSON on stdin.
# Known gaps: a background call (Post fires as the task starts); gitignored files; a command that cds into another
# repo's main checkout from outside the repo of the cwd; a write outside the repo of the cwd.
# Escape hatch: start the session with GIT_FLOW_MAIN_WORKTREE=1.
set -Eeuo pipefail

[[ ${GIT_FLOW_MAIN_WORKTREE:-} == 1 ]] && exit 0
export GIT_OPTIONAL_LOCKS=0 # never take the index lock from under a concurrent git command

event='' applies=''
# An internal error exits 0 so the call goes on. Pre leaves an error marker in place of its snapshot (unless the state
# dir is a symlink or not ours), and Post reports the marker, or its own failure, as a failed check.
# shellcheck disable=SC2329 # called from the traps
fail() {
    trap - ERR EXIT
    if [[ $event == PreToolUse && -n $applies && -n $snap && ! -L $dir && -O $dir ]]; then
        { jq -n --arg r "$1" '{error: $r}' >"$snap.tmp.$$" && mv "$snap.tmp.$$" "$snap"; } || true
    fi
    case $event in
        PostToolUse | PostToolUseFailure)
            jq -n --arg e "$event" --arg m "main-worktree-state check failed ($1): the main checkout was not compared" \
                '{hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}' || true
            ;;
    esac
    exit 0
}
trap 'fail "line $LINENO: ${BASH_COMMAND:0:60}"' ERR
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
    local -a fields=() ents=() eidx=() elig=() hs=()
    branch=$(git -C "$top" symbolic-ref -q --short HEAD 2>/dev/null) || branch=
    head=$(git -C "$top" rev-parse -q --verify HEAD 2>/dev/null) || head=
    git -C "$top" status --porcelain=v1 -z --untracked-files=all >"$dir/$$.status"
    if (($(tr -cd '\0' <"$dir/$$.status" | wc -c) > 2000)); then # a huge untracked tree: list its directories only
        git -C "$top" status --porcelain=v1 -z --untracked-files=normal >"$dir/$$.status"
    fi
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
    # The entries and hashes go to jq on stdin, NUL-separated: a big tree would overflow its arguments.
    if ((n)); then printf '%s\0' "${ents[@]}" "${hs[@]}"; fi \
        | jq -Rs --arg top "$top" --arg branch "$branch" --arg head "$head" --argjson n "$n" \
            'split("\u0000") | (if length > 0 then .[:-1] else . end) as $p
            | {top: $top, branch: $branch, head: $head, entries: $p[:$n], hashes: $p[$n:]}'
}

case $event in
    PreToolUse)
        [[ -n $cwd && -n $snap ]] || exit 0
        top=$(mwl_repo_main_top "$cwd") || exit 0
        applies=1
        [[ ! -L $dir ]] || fail "$dir is a symlink"
        (umask 077 && mkdir -p "$dir") && chmod 700 "$dir"
        [[ -O $dir ]] || fail "$dir is not owned by this user"
        find "$dir" -type f -mtime +0 -delete # an interrupted call never reaches Post
        state "$top" >"$snap.tmp.$$"
        mv "$snap.tmp.$$" "$snap"
        ;;
    PostToolUse | PostToolUseFailure)
        [[ -n $snap && -f $snap ]] || exit 0
        [[ ! -L $dir && -O $dir ]] || fail "$dir is a symlink or not owned by this user"
        old=$snap
        if [[ $bg == true ]]; then # its Post fires as the task starts: nothing to compare yet
            rm -f "$snap"
            exit 0
        fi
        if ! jq -e '(.top | type) == "string" and (.entries | type) == "array"' "$old" >/dev/null 2>&1; then
            reason=$(jq -r '.error // empty' "$old" 2>/dev/null) || reason=
            rm -f "$snap"
            fail "${reason:-unreadable snapshot}"
        fi
        top=$(jq -r .top "$old") # the snapshot's checkout, not the cwd's: a command can cd into another repo
        cur=$dir/$$.cur
        state "$top" >"$cur"
        default=$(mwl_default_ref "$top")
        # A HEAD move is a change unless it only fast-forwards to what the remote branch has (git pull --ff-only), and
        # that ref was last updated by a fetch or pull: `git push` logs "update by push" in the ref's reflog (git 2.53),
        # a pull "pull ...: fast-forward", so commit and push would look like a pull otherwise.
        ho=$(jq -r .head "$old") hn=$(jq -r .head "$cur") ob=$(jq -r .branch "$old") headmoved=false
        if [[ $ho != "$hn" ]]; then
            ref=origin/$ob
            [[ $ob =~ ^[A-Za-z0-9._/-]+$ ]] && git -C "$top" rev-parse -q --verify "$ref" >/dev/null 2>&1 || ref=$default
            headmoved=true
            if [[ -n $ho && -n $hn ]] && git -C "$top" merge-base --is-ancestor "$ho" "$hn" 2>/dev/null \
                && git -C "$top" merge-base --is-ancestor "$hn" "$ref" 2>/dev/null \
                && [[ $(git -C "$top" reflog -1 --format=%gs "$ref" 2>/dev/null) != "update by push"* ]]; then headmoved=false; fi
        fi
        report=$(jq -n --slurpfile o "$old" --slurpfile n "$cur" --arg e "$event" --arg top "$top" --arg d "${default#origin/}" \
            --argjson hm "$headmoved" '
        def list: .[:20] | map("`" + . + "`") | join(", ");
        def more: if length > 20 then " and " + ((length - 20) | tostring) + " more" else "" end;
        def br: if . == "" then "(detached)" else . end;
        $o[0] as $o | $n[0] as $n
        | ([$o.entries, $o.hashes] | transpose | map({key: .[0], value: .[1]}) | from_entries) as $om
        | [range(0; $n.entries | length) as $i | $n.entries[$i] as $e
            | select(($om | has($e) | not) or ($om[$e] != "" and $n.hashes[$i] != "" and $om[$e] != $n.hashes[$i]))
            | $e[3:]] as $paths
        | ($n.entries | map({key: .[3:], value: 1}) | from_entries) as $np
        | [$o.entries[] | .[3:] | select(. as $p | $np | has($p) | not)] as $gone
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
        if [[ -n $report ]]; then
            h=$(dirname "${BASH_SOURCE[0]}")/harness-log.sh
            # Logged in the background, so the log never eats into this hook's timeout.
            [[ ! -x $h ]] || { "$h" decision main-worktree-state report <<<"$input" >/dev/null 2>&1 & }
            printf '%s\n' "$report"
        fi
        ;;
esac
exit 0
