#!/usr/bin/env bash
# PreToolUse hook for Bash: in a repo that follows git-flow (its CLAUDE.md or AGENTS.md has a `## Git profile`),
# files change only in the issue's own worktree, never in the main checkout. The Edit/Write guard
# (main-worktree-guard.sh) denies file edits there; this one asks when a Bash command that is known to write runs in
# the main checkout: a package manager (pnpm, npm, npx, corepack, uv, pip, pip3), `make tidy`, `git add`,
# `git commit`, `sed` with an in-place flag, or a `>`/`>>` redirect into a file of the main checkout.
# It asks, never denies: the list of writers is never complete, and the hook sees the command string and the shell's
# cwd, not the files the command touches. The cwd can reset to the start folder between calls, so a leading
# `cd <worktree> &&`, a `cd` before the writer or `git -C <worktree>` moves the check to that directory.
# Reads the hook JSON on stdin. It fails toward ask: an unexpected error asks, never lets the command through.
# Escape hatch: start the session with GIT_FLOW_MAIN_WORKTREE=1 (the same as the Edit/Write guard).
# The `~/` case patterns match a literal tilde on purpose.
# shellcheck disable=SC2088
set -euo pipefail
# Byte indexing: ${s:i:1} in a UTF-8 locale counts characters from the start, which made the parse 40% slower.
export LC_ALL=C

[[ ${GIT_FLOW_MAIN_WORKTREE:-} == 1 ]] && exit 0

emit() { # emit <reason>: ask with the reason, through jq when it works
    if command -v jq >/dev/null 2>&1; then
        jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask",
            permissionDecisionReason: $r}}'
    else
        printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"main-worktree-bash-guard: jq is missing, cannot read the command"}}'
    fi
    exit 0
}
trap 'emit "main-worktree-bash-guard failed (line $LINENO: $BASH_COMMAND): asking instead of letting the command through"' ERR
# An exit the ERR trap doesn't see (an unset variable under set -u) asks too: a hook that exits non-zero lets the call
# through.
trap 'rc=$?; ((rc == 0)) || emit "main-worktree-bash-guard exited with status $rc: asking instead of letting the command through"' EXIT

# shellcheck source=main-worktree-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/main-worktree-lib.sh"

input=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
[[ -n $cmd ]] || exit 0
# Cheap early exit for a command with no writer's name or redirect in it (before the parse and git run).
case $cmd in
    *'>'* | *npm* | *npx* | *corepack* | *uv* | *pip* | *make* | *commit* | *add* | *sed*) ;;
    *) exit 0 ;;
esac

# Heredoc bodies are data: drop the lines after `<<EOF`, `<<'EOF'` or `<<-EOF` up to the delimiter.
strip_heredocs() { # strip_heredocs <command>: print it without heredoc bodies
    local line l delim='' dash=0 out='' re='<<(-?)[[:space:]]*["'"'"']?([A-Za-z_][A-Za-z0-9_]*)'
    while IFS= read -r line || [[ -n $line ]]; do
        if [[ -n $delim ]]; then
            l=$line
            if ((dash)); then l=${l#"${l%%[!$'\t']*}"}; fi
            if [[ $l == "$delim" ]]; then delim=''; fi
            continue
        fi
        out+=$line$'\n'
        if [[ $line =~ $re && $line != *'<<<'* ]]; then
            delim=${BASH_REMATCH[2]}
            dash=0
            if [[ -n ${BASH_REMATCH[1]} ]]; then dash=1; fi
        fi
    done <<<"$1"
    printf '%s' "$out"
}

# resolve_dir <base> <arg>: print the directory a `cd <arg>` or `git -C <arg>` reaches from <base>, or return 1 when
# the argument holds a variable, a command substitution or another user's home.
resolve_dir() {
    local base=$1 arg=$2
    case $arg in
        *'$'* | *'`'*) return 1 ;;
        '~') arg=${HOME:-} ;;
        '~/'*) arg=${HOME:-}/${arg:2} ;;
        '~'*) return 1 ;;
    esac
    [[ -n $arg ]] || return 1
    if [[ $arg == /* ]]; then printf '%s\n' "$arg"; else printf '%s\n' "$base/$arg"; fi
}

# What the parse finds: each writer or redirect with the directory it runs in.
f_dir=()
f_kind=()
f_target=()
add_finding() { # add_finding <dir> <kind> [<redirect target>]
    f_dir+=("$1")
    f_kind+=("$2")
    f_target+=("${3-}")
}

words=()
redirect_pending=0
w=''
inword=0

flush_word() {
    if ((inword)); then
        if ((redirect_pending)); then
            add_finding "$cwd" "a redirect" "$w"
            redirect_pending=0
        else
            words+=("$w")
        fi
    fi
    w=''
    inword=0
}

process_segment() {
    local n=${#words[@]} s=0 j a base sub d gdir=$cwd arg
    ((n > 0)) || return 0
    # Leading VAR=value words and wrappers that only run what follows.
    while ((s < n)); do
        a=${words[s]}
        case $a in
            [A-Za-z_]*=* | '{' | '!' | if | then | do | else | elif | while | until | time | env | command | nohup)
                s=$((s + 1))
                ;;
            rtk)
                s=$((s + 1))
                if ((s < n)) && [[ ${words[s]} == proxy ]]; then s=$((s + 1)); fi
                ;;
            mise)
                if ((s + 1 < n)) && [[ ${words[s + 1]} == exec ]]; then
                    j=$((s + 2))
                    while ((j < n)) && [[ ${words[j]} != -- ]]; do j=$((j + 1)); done
                    ((j < n)) || break
                    s=$((j + 1))
                else
                    break
                fi
                ;;
            *) break ;;
        esac
    done
    ((s < n)) || return 0
    base=${words[s]##*/}
    j=$((s + 1))
    case $base in
        cd)
            while ((j < n)) && [[ ${words[j]} == -[LPe@] ]]; do j=$((j + 1)); done
            if ((j < n)) && [[ ${words[j]} == -- ]]; then j=$((j + 1)); fi
            if ((j >= n)); then arg='~'; else arg=${words[j]}; fi
            if d=$(resolve_dir "$cwd" "$arg"); then cwd=$d; fi
            ;;
        pnpm | npm | npx | corepack | uv | pip | pip3)
            add_finding "$cwd" "$base"
            ;;
        make | gmake)
            while ((j < n)); do
                a=${words[j]}
                if [[ $a == -C ]] && ((j + 1 < n)); then
                    if d=$(resolve_dir "$gdir" "${words[j + 1]}"); then gdir=$d; fi
                    j=$((j + 1))
                elif [[ $a == tidy ]]; then
                    add_finding "$gdir" "make tidy"
                fi
                j=$((j + 1))
            done
            ;;
        git)
            while ((j < n)); do
                a=${words[j]}
                case $a in
                    -C)
                        if ((j + 1 < n)) && d=$(resolve_dir "$gdir" "${words[j + 1]}"); then gdir=$d; fi
                        j=$((j + 2))
                        ;;
                    -c | --config-env | --git-dir | --work-tree | --namespace | --exec-path) j=$((j + 2)) ;;
                    -*) j=$((j + 1)) ;;
                    *) break ;;
                esac
            done
            if ((j < n)); then
                sub=${words[j]}
                case $sub in
                    add | commit) add_finding "$gdir" "git $sub" ;;
                esac
            fi
            ;;
        sed)
            while ((j < n)); do
                a=${words[j]}
                case $a in
                    --in-place | --in-place=*) add_finding "$cwd" "sed --in-place" ;;
                    -i* | -[A-Za-z]*i*) add_finding "$cwd" "sed -i" ;;
                esac
                j=$((j + 1))
            done
            ;;
    esac
}

end_segment() {
    flush_word
    process_segment
    words=()
    redirect_pending=0
}

# Split into segments and words, quotes removed. Text inside quotes is data: no separator, redirect or comment there.
parse() {
    local c c2 q='' i=0 len=${#1} tok
    while ((i < len)); do
        c=${1:i:1}
        i=$((i + 1))
        if [[ $q == s ]]; then
            if [[ $c == "'" ]]; then q=''; else w+=$c; fi
            continue
        elif [[ $q == d ]]; then
            case $c in
                '"') q='' ;;
                \\)
                    w+=${1:i:1}
                    i=$((i + 1))
                    ;;
                *) w+=$c ;;
            esac
            continue
        fi
        case $c in
            "'")
                q=s
                inword=1
                ;;
            '"')
                q=d
                inword=1
                ;;
            \\)
                c2=${1:i:1}
                i=$((i + 1))
                if [[ $c2 != $'\n' ]]; then
                    w+=$c2
                    inword=1
                fi
                ;;
            ' ' | $'\t') flush_word ;;
            $'\n' | ';' | '|' | '(' | ')' | '`') end_segment ;;
            '&')
                if [[ ${1:i:1} == '>' ]]; then
                    flush_word
                    i=$((i + 1))
                    while [[ ${1:i:1} == '>' ]]; do i=$((i + 1)); done
                    redirect_pending=1
                else
                    end_segment
                fi
                ;;
            '>')
                # An fd number before it (2>) is not an argument.
                if ((inword)) && [[ $w =~ ^[0-9]+$ ]]; then
                    w=''
                    inword=0
                else
                    flush_word
                fi
                while [[ ${1:i:1} == '>' || ${1:i:1} == '|' ]]; do i=$((i + 1)); done
                if [[ ${1:i:1} == '&' ]]; then
                    # >&2 and >&- duplicate a descriptor; >&file writes to the file.
                    i=$((i + 1))
                    tok=''
                    while ((i < len)) && [[ ${1:i:1} != [[:space:]\;\&\|\(\)] ]]; do
                        tok+=${1:i:1}
                        i=$((i + 1))
                    done
                    if [[ -n $tok && ! $tok =~ ^([0-9]+|-)$ ]]; then add_finding "$cwd" "a redirect" "$tok"; fi
                elif [[ ${1:i:1} != '(' ]]; then
                    redirect_pending=1
                fi
                ;;
            '#')
                if ((inword)); then
                    w+=$c
                else
                    while ((i < len)) && [[ ${1:i:1} != $'\n' ]]; do i=$((i + 1)); done
                fi
                ;;
            *)
                w+=$c
                inword=1
                ;;
        esac
    done
    end_segment
}

# The parse reads a character per loop turn, about 5 KB a second, and strip_heredocs a line per turn: a longer
# command would run into the hook's timeout, which lets the call through. Ask instead of reading it. Heredoc bodies
# count only toward the first, looser limit (real commands reach 18 KB, mostly heredoc bodies).
((${#cmd} <= 100000)) || emit "main-worktree-bash-guard: the command is too long to read (${#cmd} characters): asking in case it writes into a git-flow repo's main checkout"
body=$(strip_heredocs "$cmd")
((${#body} <= 8000)) || emit "main-worktree-bash-guard: the command is too long to read (${#body} characters without heredoc bodies): asking in case it writes into a git-flow repo's main checkout"
parse "$body"
((${#f_kind[@]})) || exit 0
[[ -n $cwd ]] || emit "main-worktree-bash-guard: no working directory in the hook input: cannot tell which repo the command writes to"

for ((k = 0; k < ${#f_kind[@]}; k++)); do
    dir=${f_dir[k]}
    kind=${f_kind[k]}
    if [[ $kind == "a redirect" ]]; then
        t=${f_target[k]}
        case $t in
            '' | /dev/* | *'$'* | *'`'*) continue ;;
            '~') t=${HOME:-} ;;
            '~/'*) t=${HOME:-}/${t:2} ;;
        esac
        [[ $t == /* ]] || t=$dir/$t
        # The target's own directory decides: its nearest existing ancestor, so a linked worktree under the main
        # checkout's tree is not the main worktree.
        dir=${t%/*}
        while [[ -n $dir && ! -d $dir ]]; do dir=${dir%/*}; done
        [[ -n $dir ]] || dir=/
        kind="a redirect into $t"
    fi
    rc=0
    top=$(mwl_main_top "$dir") || rc=$?
    if ((rc == 1)); then continue; fi
    ((rc == 0)) || exit "$rc"
    default=$(mwl_default_ref "$top")
    emit "main-worktree-bash-guard: $kind writes into the main checkout of $top, which stays on a clean ${default#origin/} (git-flow: files change only in the issue's worktree). Start the command with \`cd <worktree> &&\` or use \`git -C <worktree>\` (git-flow references/worktrees.md), because the shell's cwd can reset to the start folder between calls. If the main checkout is meant, start the session with GIT_FLOW_MAIN_WORKTREE=1."
done
exit 0
