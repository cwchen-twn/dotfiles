# shellcheck shell=bash
# Sourced by the Bash hooks that read a command string (main-worktree-bash-guard.sh): drops heredoc
# bodies, which are data, from the text they parse. Not executable and not a hook itself. The caller sets LC_ALL=C
# (byte indexing) and finds this file through the directory of its own script.

# heredoc_delim <line>: set hd_delim (quotes removed) and hd_dash from the first `<<WORD` of the line that is outside
# quotes and comments, and is not a here-string (`<<<`) or an arithmetic shift (`$((1<<n))`); hd_delim is empty when
# there is none. The word ends at whitespace or one of ; & | < > ( ).
# A quoted string or substitution may span lines: hd_q and hd_stk carry the state at the end of a line to the next one
# (the caller sets them empty at the start), so a `<<` on the second line of a multi-line quoted string is text.
hd_q=''
hd_stk=''
hd_delim=''
hd_dash=0
hd_quoted=0
heredoc_delim() {
    local s=$1 i=0 len=${#1} c q=$hd_q j word='' prev=' ' stk=$hd_stk
    hd_delim=''
    hd_dash=0
    hd_quoted=0
    # A line with no quote, escape, substitution or `<<` leaves the state as it is.
    [[ $s == *[\'\"\\\`\(\)]* || $s == *'<<'* ]] || return 0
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
                                if [[ $prev == ' ' || $prev == $'\t' ]]; then
                                    hd_q=$q hd_stk=$stk
                                    return 0
                                fi
                                ;;
                            '<')
                                if [[ ${s:i:3} == '<<<' ]]; then
                                    i=$((i + 2))
                                elif [[ ${s:i:2} == '<<' ]]; then
                                    if [[ ${s:0:i} == *'(('* && ${s:i} == *'))'* || ${s:0:i} == *'$['* && ${s:i} == *']'* ]]; then
                                        i=$((i + 1))
                                    else
                                        # The first heredoc of the line sets the delimiter; the scan goes on to
                                        # the end of the line, so the quote state after it holds a `"$(` still open
                                        # (`x="$(cat <<'EOF'`) and a quote opened after the word. A later `<<` on
                                        # the line is skipped, as before.
                                        j=$((i + 2))
                                        local dash=0 quoted=0
                                        word=''
                                        if [[ ${s:j:1} == '-' ]]; then
                                            dash=1
                                            j=$((j + 1))
                                        fi
                                        while [[ ${s:j:1} == ' ' || ${s:j:1} == $'\t' ]]; do j=$((j + 1)); done
                                        while ((j < len)); do
                                            c=${s:j:1}
                                            case $c in
                                                [[:space:]] | ';' | '&' | '|' | '<' | '>' | '(' | ')') break ;;
                                                "'" | '"' | \\) quoted=1 ;;
                                                *) word+=$c ;;
                                            esac
                                            j=$((j + 1))
                                        done
                                        if [[ -z $hd_delim ]]; then
                                            hd_delim=$word
                                            hd_dash=$dash
                                            hd_quoted=$quoted
                                        fi
                                        c=' '
                                        i=$((j - 1))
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
    # A quote still open at the end of the line holds the newline, so bash starts the body later than the next line:
    # the `<<` is not taken for a heredoc, and the lines after it are parsed (stricter, never hiding a command).
    if [[ -n $q ]]; then hd_delim=''; fi
    hd_q=$q
    hd_stk=$stk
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
    hd_q=''
    hd_stk=''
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
