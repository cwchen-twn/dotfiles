#!/usr/bin/env bash
# PreToolUse hook for Bash: in a repo that follows git-flow (its CLAUDE.md or AGENTS.md has a `## Git profile`),
# files change only in the issue's own worktree, never in the main checkout. The Edit/Write guard
# (main-worktree-guard.sh) denies file edits there; this one asks when a Bash command that is known to write runs in
# the main checkout: a package manager (pnpm, npm, npx, yarn, bun, bunx, corepack, uv, pip, pip3), `make tidy`/`updatedep`, `git add`,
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
    *'>'* | *npm* | *npx* | *bun* | *yarn* | *corepack* | *uv* | *pip* | *make* | *commit* | *add* | *sed*) ;;
    *) exit 0 ;;
esac

# heredoc_delim <line>: set hd_delim (quotes removed) and hd_dash from the first `<<WORD` of the line that is outside
# quotes and comments, and is not a here-string (`<<<`) or an arithmetic shift (`$((1<<n))`); hd_delim is empty when
# there is none. The word ends at whitespace or one of ; & | < > ( ).
hd_delim=''
hd_dash=0
hd_quoted=0
heredoc_delim() {
    local s=$1 i=0 len=${#1} c q='' j word='' prev=' ' stk=''
    hd_delim=''
    hd_dash=0
    hd_quoted=0
    [[ $s == *'<<'* ]] || return 0
    # stk holds one letter per open `$(`, `(` or backtick: d when it was opened inside double quotes (the quote
    # resumes at its end), n otherwise. A `<<` inside `"$(cat <<'EOF'` is a real heredoc.
    while ((i < len)); do
        c=${s:i:1}
        if [[ $q == s ]]; then
            if [[ $c == "'" ]]; then q=''; fi
        else
            case $c in
                \\)
                    i=$((i + 1))
                    ;;
                '$')
                    if [[ ${s:i+1:1} == '(' ]]; then
                        stk+=${q:-n}
                        q=''
                        i=$((i + 1))
                    fi
                    ;;
                '`')
                    if [[ $stk == *B ]]; then
                        stk=${stk%B}
                        q=d
                    elif [[ $stk == *b ]]; then
                        stk=${stk%b}
                    elif [[ $q == d ]]; then
                        stk+=B
                        q=''
                    else
                        stk+=b
                    fi
                    ;;
                *)
                    if [[ $q == d ]]; then
                        if [[ $c == '"' ]]; then q=''; fi
                    else
                        case $c in
                            "'") q=s ;;
                            '"') q=d ;;
                            '(') stk+=n ;;
                            ')')
                                if [[ -n $stk && $stk != *[bB] ]]; then
                                    if [[ $stk == *d ]]; then q=d; fi
                                    stk=${stk%?}
                                fi
                                ;;
                            '#')
                                if [[ $prev == ' ' || $prev == $'\t' ]]; then return 0; fi
                                ;;
                            '<')
                                if [[ ${s:i:3} == '<<<' ]]; then
                                    i=$((i + 2))
                                elif [[ ${s:i:2} == '<<' ]]; then
                                    if [[ ${s:0:i} == *'(('* && ${s:i} == *'))'* ]]; then
                                        i=$((i + 1))
                                    else
                                        j=$((i + 2))
                                        if [[ ${s:j:1} == '-' ]]; then
                                            hd_dash=1
                                            j=$((j + 1))
                                        fi
                                        while [[ ${s:j:1} == ' ' || ${s:j:1} == $'\t' ]]; do j=$((j + 1)); done
                                        while ((j < len)); do
                                            c=${s:j:1}
                                            case $c in
                                                [[:space:]] | ';' | '&' | '|' | '<' | '>' | '(' | ')') break ;;
                                                "'" | '"' | \\) hd_quoted=1 ;;
                                                *) word+=$c ;;
                                            esac
                                            j=$((j + 1))
                                        done
                                        hd_delim=$word
                                        return 0
                                    fi
                                fi
                                ;;
                        esac
                    fi
                    ;;
            esac
        fi
        prev=$c
        i=$((i + 1))
    done
}

# Heredoc bodies are data: drop the lines after a `<<EOF`, `<<'EOF'` or `<<-EOF` up to the delimiter. A heredoc that
# never closes (the `<<` was not one) keeps its lines, so they are parsed.
# A body is not read line by line: a `read` loop turn per line plus a copy of the body cost 1 s each for 100000 empty
# lines (#358). A cut off the front of a long string, or a substring of it, costs time in proportion to its length (0.5
# ms for 100 KB), and `${s#*x}` and `${s##*x}` on a long string with no `x` are quadratic (25 s for 98 KB). So the text
# is read through a window of whole lines, 1 KB at first (`win`, the rest in `rest`), that grows only to hold a body's
# closing line, and every cost of a heredoc is in proportion to its body and the window, never to the rest of the text
# (many heredocs, each pulling the rest into a copy, took 4.5 s). The closing line of a plain body comes from one
# pattern match, and the lines of an unquoted body that run a `$(...)` or a backtick from a short loop, or from one grep
# for a body over 4 KB (a fork each: about 24 at most). A `<<-` closing line, which a pattern can't find without a
# quadratic `*(...)` match, is looked for line by line.
strip_heredocs() { # strip_heredocs <command>: print it without heredoc bodies
    local win='' rest=$1$'\n' line l pre body kept after dash quoted delim out='' closed consumed
    fill() { # fill <n>: move the next n characters of rest, and the rest of their line, into win
        local ext
        if (($1 >= ${#rest})); then
            win+=$rest
            rest=''
        else
            ext=${rest:$1}
            ext=${ext%%$'\n'*}
            win+=${rest:0:$1+${#ext}+1}
            rest=${rest:$1+${#ext}+1}
        fi
    }
    grow() { fill $((${#win} < 1024 ? 1024 : ${#win})); } # double win
    while :; do
        [[ -n $win ]] || fill 1024
        [[ -n $win ]] || break
        line=${win%%$'\n'*}
        win=${win:${#line}+1}
        out+=$line$'\n'
        # ${s:i:1} costs time in proportion to the line's length, so heredoc_delim's scan grows with the square of
        # it: one 98 KB line took 24 s. The line is part of the stripped text, which may not pass 8000 characters,
        # so stop before scanning it: print the length so far (out ends in this line and one newline) and exit 3,
        # and the caller asks with the same reason as for a long stripped text. Any line counts, not only one with a
        # `<<`: 100000 empty lines took 6.7 s to loop over before the final length check did (#358).
        if ((${#out} - 1 > 8000)); then
            printf '%s' $((${#out} - 1))
            exit 3
        fi
        [[ $line == *'<<'* ]] || continue
        heredoc_delim "$line"
        [[ -n $hd_delim ]] || continue
        delim=$hd_delim
        dash=$hd_dash
        quoted=$hd_quoted
        closed=0
        body=''
        kept=''
        if ((dash)); then
            consumed=0
            while :; do
                after=${win:consumed}
                if [[ -n $after ]]; then
                    {
                        while IFS= read -r line; do
                            consumed=$((consumed + ${#line} + 1))
                            l=${line#"${line%%[!$'\t']*}"}
                            if [[ $l == "$delim" ]]; then
                                closed=1
                                break
                            fi
                            if ((! quoted)) && [[ $line == *\$\(* || $line == *'`'* ]]; then kept+=$line$'\n'; fi
                        done
                    } <<<"${after%$'\n'}"
                    if ((closed)); then break; fi
                fi
                [[ -n $rest ]] || break
                grow
            done
            if ((closed)); then win=${win:consumed}; fi
        else
            # The closing line is the delimiter: the first line of win, or one after a newline. `pre` is the body up
            # to that newline. A match inside win is the first one in the text, and win grows until it holds a match
            # or all the text.
            while :; do
                if [[ $win == "$delim"$'\n'* ]]; then
                    closed=1 pre='' after=$win
                    break
                fi
                pre=${win%%$'\n'"$delim"$'\n'*}
                if [[ $pre != "$win" ]]; then
                    closed=1 body=$pre$'\n' after=${win:${#pre}+1}
                    break
                fi
                [[ -n $rest ]] || break
                grow
            done
            if ((closed)); then
                # `after` starts with the closing line: what follows it is what win holds next.
                line=${after%%$'\n'*}
                win=${after:${#line}+1}
            fi
            # A body with an unquoted delimiter runs its `$(...)` and backticks: those lines are parsed.
            if ((closed && ! quoted)) && [[ $body == *\$\(* || $body == *'`'* ]]; then
                if ((${#body} <= 4096)); then
                    while IFS= read -r line; do
                        if [[ $line == *\$\(* || $line == *'`'* ]]; then kept+=$line$'\n'; fi
                    done <<<"$body"
                else
                    # grep fails (2) or is missing (127): exit, and the caller asks, rather than drop the lines.
                    kept=$(command grep -a -F -e "\$(" -e '`' <<<"$body") || { (($? == 1)) || exit 4; }
                    kept+=$'\n'
                fi
            fi
        fi
        if ((! closed)); then
            # Never closed: the lines stay.
            out+=$win
            break
        fi
        out+=$kept
        if ((${#win} > 1024)); then # give back what the window grew past, to the end of a line
            line=${win:1024}
            line=${line%%$'\n'*}
            consumed=$((1024 + ${#line} + 1))
            if ((consumed < ${#win})); then
                rest=${win:consumed}$rest
                win=${win:0:consumed}
            fi
        fi
    done
    printf '%s' "$out"
}

# resolve_dir <base> <arg>: set rd to the directory a `cd <arg>` or `git -C <arg>` reaches from <base>, or return 1
# (rd empty) when the argument holds a variable, a command substitution or another user's home. It answers through a
# global, not a `$(...)`: a subshell per cd made a command packed with them fork thousands of times (#333).
rd=''
resolve_dir() {
    local base=$1 arg=$2
    rd=''
    case $arg in
        *'$'* | *'`'*) return 1 ;;
        '~') arg=${HOME:-} ;;
        '~/'*) arg=${HOME:-}/${arg:2} ;;
        '~'*) return 1 ;;
    esac
    [[ -n $arg ]] || return 1
    if [[ $arg == /* ]]; then rd=$arg; else rd=$base/$arg; fi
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

# The words of the segment being built are words[wbase..nw-1]. A substitution starts its own segment above the outer
# one (wbase = nw), so the outer words stay in place and nothing is copied on a push or a pop. Entries at nw and above
# are stale and ignored.
words=()
nw=0
wbase=0
redirect_pending=0
w=''
inword=0

flush_word() {
    if ((inword)); then
        if ((redirect_pending)); then
            add_finding "$cwd" "a redirect" "$w"
            redirect_pending=0
        else
            words[nw]=$w
            nw=$((nw + 1))
        fi
    fi
    w=''
    inword=0
}

process_segment() {
    local n=$nw s=$wbase j a base sub gdir=$cwd arg sed_i=0 need_script=1 rel=0 nabs=0 abs_files=() x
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
            # `cd -` and any other option: the directory is unknown, so the cwd stays.
            if [[ $arg != -* ]] && resolve_dir "$cwd" "$arg"; then cwd=$rd; fi
            ;;
        pnpm | npm | npx | yarn | bun | bunx | corepack | uv | pip | pip3)
            add_finding "$cwd" "$base"
            ;;
        make | gmake)
            while ((j < n)); do
                a=${words[j]}
                if [[ $a == -C ]] && ((j + 1 < n)); then
                    if resolve_dir "$gdir" "${words[j + 1]}"; then gdir=$rd; fi
                    j=$((j + 1))
                else
                    case $a in
                        tidy | */tidy) add_finding "$gdir" "make tidy" ;;
                        updatedep | */updatedep) add_finding "$gdir" "make updatedep" ;;
                    esac
                fi
                j=$((j + 1))
            done
            ;;
        git)
            while ((j < n)); do
                a=${words[j]}
                case $a in
                    -C)
                        if ((j + 1 < n)) && resolve_dir "$gdir" "${words[j + 1]}"; then gdir=$rd; fi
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
            # The script is the first operand unless -e or -f gave it; the other operands are files. A file given by
            # an absolute path is judged by its own directory, a relative one (or none) by the cwd.
            while ((j < n)); do
                a=${words[j]}
                case $a in
                    --in-place | --in-place=*) sed_i=1 ;;
                    -e | -f)
                        need_script=0
                        j=$((j + 1))
                        ;;
                    --expression=* | --file=*) need_script=0 ;;
                    -i* | -[A-Za-z]*i*) sed_i=1 ;;
                    -*) ;;
                    *)
                        if ((need_script)); then
                            need_script=0
                        elif [[ $a == /* || $a == '~/'* ]]; then
                            abs_files[nabs]=$a
                            nabs=$((nabs + 1))
                        else
                            rel=1
                        fi
                        ;;
                esac
                j=$((j + 1))
            done
            if ((sed_i)); then
                for ((x = 0; x < nabs; x++)); do add_finding "$cwd" "sed -i" "${abs_files[x]}"; done
                if ((rel || nabs == 0)); then add_finding "$cwd" "sed -i"; fi
            fi
            ;;
    esac
}

end_segment() {
    flush_word
    process_segment
    nw=$wbase
    redirect_pending=0
}

# The contexts a `(`, `$(` or backtick opens, as a stack: the cwd (a `cd` inside does not leak out), the quote state to
# return to and, for a substitution (kind s or b), the outer command's words and the word being built, since the
# substitution is part of that word. Kind p is a plain subshell.
sd=0
q=''
sq_kind=()
sq_cwd=()
sq_q=()
sq_w=()
sq_redir=()
sq_n=()
sq_base=()

push_ctx() { # push_ctx <p|s|b>
    sq_kind[sd]=$1
    sq_cwd[sd]=$cwd
    sq_q[sd]=$q
    if [[ $1 != p ]]; then
        sq_w[sd]=$w
        sq_redir[sd]=$redirect_pending
        sq_n[sd]=$nw
        sq_base[sd]=$wbase
        wbase=$nw
        w=''
        inword=0
        redirect_pending=0
    fi
    q=''
    sd=$((sd + 1))
}

# pop_ctx: the matching `)` or backtick closed the top context (the caller has ended the inner segment). A substitution
# puts back the outer words and word; a `$` in the word marks that its value is unknown.
pop_ctx() {
    sd=$((sd - 1))
    cwd=${sq_cwd[sd]}
    q=${sq_q[sd]}
    if [[ ${sq_kind[sd]} != p ]]; then
        nw=${sq_n[sd]}
        wbase=${sq_base[sd]}
        w=${sq_w[sd]}'$'
        inword=1
        redirect_pending=${sq_redir[sd]}
    fi
}

# Split into segments and words, quotes removed. Text inside quotes is data: no separator, redirect or comment there,
# except a `$(` or backtick inside double quotes, which runs commands.
parse() {
    local c c2 i=0 len=${#1} tok
    sd=0
    nw=0
    wbase=0
    q=''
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
                '$')
                    if [[ ${1:i:1} == '(' ]]; then
                        i=$((i + 1))
                        push_ctx s
                    else
                        w+=$c
                    fi
                    ;;
                '`') push_ctx b ;;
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
            $'\n' | ';' | '|') end_segment ;;
            '(')
                if ((inword)) && [[ $w == *'$' ]]; then
                    w=${w%?}
                    push_ctx s
                else
                    end_segment
                    push_ctx p
                fi
                ;;
            ')')
                end_segment
                if ((sd > 0)) && [[ ${sq_kind[sd - 1]} != b ]]; then pop_ctx; fi
                ;;
            '`')
                if ((sd > 0)) && [[ ${sq_kind[sd - 1]} == b ]]; then
                    end_segment
                    pop_ctx
                else
                    push_ctx b
                fi
                ;;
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
                    if [[ -z $tok ]]; then
                        redirect_pending=1
                    elif [[ ! $tok =~ ^([0-9]+|-)$ ]]; then
                        add_finding "$cwd" "a redirect" "$tok"
                    fi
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

# The parse reads a character per loop turn and strip_heredocs a line per turn, so the cost is linear in the length
# (a push or pop of a substitution copies nothing), and a cd, git -C or make -C forks nothing (resolve_dir answers in
# `rd`). At 8000 characters it took 0.3 s for plain words and up to 1 s for the worst shapes measured ((cd) repeated,
# $(cd d) repeated in one segment, arithmetic, subshells; 3 s before #333): about 8 KB a second at worst. The unquoted
# heredoc with 7900 characters of kept $(cd)(cd) lines and 100000 in all took 1.2 s.
# Under the load of other agents' gates the same inputs took twice as long, so the hook's timeout is 20 s
# (settings.json.tmpl, #333) and its test asks each case to finish within a quarter of it.
# A longer command would run into the hook's timeout, which lets the call through. Ask instead of reading it. Heredoc bodies
# count only toward the first, looser limit (real commands reach 18 KB, mostly heredoc bodies). strip_heredocs checks
# the second limit itself before it scans a line for a heredoc (exit 3). Each finding's directory costs up to 3 git
# calls (about 10 ms): a directory found not to be a main checkout is remembered, and the 33rd distinct lookup asks
# (8000 characters hold over 1000 findings, which took 20 s of lookups and ran into the timeout).
((${#cmd} <= 100000)) || emit "main-worktree-bash-guard: the command is too long to read (${#cmd} characters): asking in case it writes into a git-flow repo's main checkout"
too_long() { # too_long <length>: ask, the stripped text is over its cap
    emit "main-worktree-bash-guard: the command is too long to read ($1 characters without heredoc bodies): asking in case it writes into a git-flow repo's main checkout"
}
rc=0
body=$(strip_heredocs "$cmd") || rc=$?
if ((rc == 3)); then too_long "$body"; fi
((rc == 0)) || exit "$rc"
((${#body} <= 8000)) || too_long "${#body}"
parse "$body"
((${#f_kind[@]})) || exit 0
[[ -n $cwd ]] || emit "main-worktree-bash-guard: no working directory in the hook input: cannot tell which repo the command writes to"

checked=$'\n'
lookups=0
for ((k = 0; k < ${#f_kind[@]}; k++)); do
    dir=${f_dir[k]}
    kind=${f_kind[k]}
    t=${f_target[k]}
    if [[ -n $t ]]; then
        case $t in
            /dev/*) continue ;;
            *'$'* | *'`'*)
                # A redirect target with an absolute (or ~/) prefix before the first variable is judged by the
                # prefix's directory. Any other path, and a sed operand, can't be resolved: the cwd decides.
                pre=${t%%[\$\`]*}
                if [[ $kind != "a redirect" ]]; then pre=; fi
                case $pre in
                    '~/'*) t=${HOME:-}/${pre:2} ;;
                    /*) t=$pre ;;
                    *) t='' ;;
                esac
                ;;
            '~') t=${HOME:-} ;;
            '~/'*) t=${HOME:-}/${t:2} ;;
        esac
    fi
    if [[ -n $t ]]; then
        [[ $t == /* ]] || t=$dir/$t
        # The target's own directory decides, so a linked worktree under the main checkout's tree is not the main
        # worktree.
        dir=${t%/*}
        if [[ $kind == "a redirect" ]]; then kind="a redirect into $t"; else kind="$kind on $t"; fi
    fi
    # The nearest existing ancestor: the command may create the directory (mkdir -p pkg && cd pkg && npm init).
    while [[ -n $dir && ! -d $dir ]]; do dir=${dir%/*}; done
    [[ -n $dir ]] || dir=/
    # A directory already found not to be a main checkout is not looked up again, and the lookups are capped. A name
    # with a newline never uses the newline-delimited list: "A<NL>B" would match the entries A and B.
    [[ $dir != *$'\n'* && $checked == *$'\n'"$dir"$'\n'* ]] && continue
    lookups=$((lookups + 1))
    ((lookups <= 32)) || emit "main-worktree-bash-guard: the command writes into too many places to check (over 32 directories): asking in case one is the main checkout of a git-flow repo"
    rc=0
    top=$(mwl_main_top "$dir") || rc=$?
    if ((rc == 1)); then
        # Nor is a name with a newline remembered: "/tmp/x<NL>/main/checkout" would match the main checkout later.
        [[ $dir == *$'\n'* ]] || checked+=$dir$'\n'
        continue
    fi
    ((rc == 0)) || exit "$rc"
    default=$(mwl_default_ref "$top")
    emit "main-worktree-bash-guard: $kind writes into the main checkout of $top, which stays on a clean ${default#origin/} (git-flow: files change only in the issue's worktree). Start the command with \`cd <worktree> &&\` or use \`git -C <worktree>\` (git-flow references/worktrees.md), because the shell's cwd can reset to the start folder between calls. If the main checkout is meant, start the session with GIT_FLOW_MAIN_WORKTREE=1."
done
exit 0
