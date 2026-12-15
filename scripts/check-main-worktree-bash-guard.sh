#!/bin/bash
# The main-worktree-bash-guard hook asks when a Bash command that is known to write (a package manager, make tidy,
# git add, git commit, sed -i, a redirect into a file) runs in the main checkout of a repo with a `## Git profile`,
# and passes everything else: read-only commands, anything in a linked worktree, a repo without a profile, a
# directory outside any repo. The Edit/Write guard shares its detection (main-worktree-lib.sh), so a few cases check
# that one too.
# A fixture repo (profile, main checkout plus a linked worktree), a repo without a profile and a plain directory are
# built in a temporary directory outside any repo. The hook input is the sanitized capture of a real PreToolUse
# call (scripts/fixtures/pretooluse-bash.json) with cwd and tool_input.command filled in. The commands are taken from
# real sessions. A case that cannot run (no jq, no hook) fails.
#   scripts/check-main-worktree-bash-guard.sh [path to the Bash hook]
# The single-quoted strings below hold literal $ and backticks on purpose.
# shellcheck disable=SC2016
set -euo pipefail
# The times builtin and TIMEFORMAT print the locale's decimal point (0m1,234s under de_DE), which awk reads as 0.
export LC_ALL=C

# A git hook exports GIT_DIR and friends, which would send the fixture's git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)
# A session started with the escape hatch would make every case pass silently.
unset GIT_FLOW_MAIN_WORKTREE

hook=${1:-home/dot_claude/hooks/executable_main-worktree-bash-guard.sh}
edit_hook=$(dirname "$hook")/executable_main-worktree-guard.sh
template=scripts/fixtures/pretooluse-bash.json
for f in "$hook" "$edit_hook"; do
    [ -f "$f" ] || {
        echo "check-main-worktree-bash-guard: $f is not a file" >&2
        exit 1
    }
done
[ -f "$template" ] || {
    echo "check-main-worktree-bash-guard: $template is missing" >&2
    exit 1
}
command -v jq >/dev/null || {
    echo "check-main-worktree-bash-guard: jq is missing" >&2
    exit 1
}
abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
hook=$(abs "$hook")
edit_hook=$(abs "$edit_hook")
template=$(abs "$template")

# Outside any repo: the "plain" directory and HOME must not sit inside a checkout. Under build/ they did, and in CI,
# where the checkout is the main worktree of a repo with a Git profile, every "outside a repo" case asked.
fx=$(mktemp -d)
fx=$(cd "$fx" && pwd -P)
trap 'rm -rf "$fx"' EXIT
if git -C "$fx" rev-parse --show-toplevel >/dev/null 2>&1; then
    echo "check-main-worktree-bash-guard: the fixture dir $fx is inside a git repo; set TMPDIR to a dir outside one" >&2
    exit 1
fi
mkdir -p "$fx/home" "$fx/repo" "$fx/noprofile" "$fx/plain" "$fx/stubbin"
# The user's global git config and hooks must not reach the fixture.
export HOME=$fx/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
g() { git -C "$1" -c core.hooksPath=/dev/null "${@:2}"; }
for r in repo noprofile; do
    g "$fx/$r" init -q -b main
    g "$fx/$r" config user.email fixture@example.org
    g "$fx/$r" config user.name fixture
done
printf '# fixture\n\n## Git profile\n\n```text\ndefault-branch: main\n```\n' >"$fx/repo/CLAUDE.md"
printf '# no profile here\n' >"$fx/noprofile/CLAUDE.md"
for r in repo noprofile; do
    g "$fx/$r" add -A
    g "$fx/$r" commit -q -m init
done
g "$fx/repo" worktree add -q -b 1-issue "$fx/repo/.claude/worktrees/1-issue"
main=$fx/repo
wt=$fx/repo/.claude/worktrees/1-issue
np=$fx/noprofile
plain=$fx/plain
mkdir -p "$main/build"

# A stub git that finds a toplevel but fails on everything else: the hook fails mid-way.
printf '#!/bin/sh\ncase "$*" in *--show-toplevel*) echo /nowhere ;; *) exit 1 ;; esac\n' >"$fx/stubbin/git"
chmod +x "$fx/stubbin/git"

fail=0
# decision <output>: ask, deny or none
decision() {
    local out=$1
    if [ -z "$out" ]; then
        echo none
    elif [ -n "$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out" 2>/dev/null)" ]; then
        jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
    else
        echo "unreadable: $out"
    fi
}
check() { # check <name> <want> <hook> <input JSON> [env var=value]...
    local name=$1 want=$2 h=$3 input=$4 out rc=0 got
    shift 4
    out=$(printf '%s' "$input" | env "$@" bash "$h" 2>/dev/null) || rc=$?
    if [ "$rc" != 0 ]; then
        echo "FAIL $name: hook exit $rc: $out" >&2
        fail=1
        return
    fi
    got=$(decision "$out")
    if [ "$got" != "$want" ]; then
        echo "FAIL $name: got $got, expected $want: $(printf '%s' "$input" | jq -r '.tool_input.command // .tool_input.file_path')" >&2
        fail=1
    else
        echo "ok   $name"
    fi
}
# t <name> <ask|none> <cwd> <command> [env var=value]...: runs $t_hook instead of $hook when it is set
t() {
    local name=$1 want=$2 cwd=$3 cmd=$4
    shift 4
    check "$name" "$want" "${t_hook:-$hook}" "$(jq -c --arg c "$cmd" --arg d "$cwd" '.cwd = $d | .tool_input.command = $c' "$template")" "$@" X=1
}

# Writers in the main checkout: ask.
t incident-corepack ask "$main" "corepack use pnpm@12.21.0"
t pnpm ask "$main" "pnpm install"
t npm ask "$main" "npm ci --ignore-scripts"
t npx ask "$main" "npx prettier --write ."
t uv ask "$main" "uv sync"
t pip ask "$main" "pip install -r requirements.txt"
t pip3 ask "$main" "pip3 install x"
t make-tidy ask "$main" "make tidy >/dev/null 2>&1; echo tidy rc=\$?; git diff --stat"
t make-tidy-plain ask "$main" "make tidy"
t make-j-tidy ask "$main" "make -j4 tidy lint"
t git-add ask "$main" "git add home/dot_claude/hooks/executable_main-worktree-guard.sh"
t git-add-all ask "$main" "git add -A && git status --short | awk '{print \$1, \$2}' | sort -k2"
t git-commit ask "$main" "git commit -F build/commit-msg.txt"
t git-commit-amend ask "$main" "git commit -a --amend --no-edit -q && git log -1 --oneline"
t git-commit-quiet ask "$main" "git commit -q -F build/msg.txt 2>&1 | grep -v Passed\\|Skipped"
t git-commit-heredoc ask "$main" $'git commit -m "$(cat <<\'EOF\'\nfix(x): y\n\nmake tidy\nEOF\n)"'
# A `<<` on a later line of a quoted string is text, not a heredoc: the write after it is a real command (found by
# a review of a removed hook, #371). The same `<<` outside a quote is a heredoc, and what it holds is data.
t heredoc-in-single-quote ask "$main" $'echo \'a\n<<EOF\'\nmake tidy\nEOF'
t heredoc-in-double-quote ask "$main" $'echo "a\n<<EOF"\nmake tidy\nEOF'
t heredoc-in-arith-bracket ask "$main" $'echo $[1<<2]\nmake tidy\n2]'
t heredoc-after-closed-quote none "$main" $'cat <<EOF\nmake tidy\nEOF'
# A heredoc opened inside `"$(` keeps the quote state: the `)"` after it closes the substitution and the quote, so
# a later quoted `<<` is text and a later bare `<<` is a heredoc (#371 review).
t heredoc-comsub-then-quoted ask "$main" $'x="$(cat <<\'EOF\'\nmsg\nEOF\n)"\necho "\n<<EOF"\nmake tidy\nEOF'
t heredoc-comsub-then-heredoc none "$main" $'x="$(cat <<\'EOF\'\nmsg\nEOF\n)"\ncat <<EOF\nmake tidy\nEOF'
# A quote opened after the heredoc word holds the newline: the body starts later, so the lines are parsed.
t heredoc-open-quote-after ask "$main" $'cat <<EOF; echo "a\n"; make tidy; echo "\nEOF\n"\nEOF'
t git-dash-c-commit ask "$main" "git -c user.name=x commit -m msg"
t git-dash-C-main ask "$plain" "git -C $main add CLAUDE.md"
t rtk-git-add ask "$main" "rtk git add CLAUDE.md"
t rtk-proxy-commit ask "$main" "rtk proxy git commit -m x"
t mise-exec-make ask "$main" "mise exec -- make tidy"
t var-prefix ask "$main" "FOO=1 pnpm install"
t sed-i ask "$main" "sed -i '/  - \"\\*\\*\\/\\*.md.tmpl\"/d' .markdownlint-cli2.yaml && git diff --stat && cat .markdownlint-cli2.yaml"
t sed-i-bak ask "$main" "sed -i.bak s/a/b/ CLAUDE.md"
t sed-Ei ask "$main" "sed -Ei s/a/b/ CLAUDE.md"
t sed-ni ask "$main" "sed -ni 1p CLAUDE.md"
t sed-in-place ask "$main" "sed --in-place s/a/b/ CLAUDE.md"
t sed-in-place-bak ask "$main" "sed --in-place=.bak s/a/b/ CLAUDE.md"
t redirect ask "$main" "echo hi > notes.txt"
t redirect-append ask "$main" "echo hi >> notes.txt"
t redirect-amp ask "$main" "make lint &> out.log"
t redirect-fd1 ask "$main" "echo hi 1>out.log"
t redirect-build ask "$main" "git log --oneline > build/log.txt"
t redirect-abs ask "$plain" "echo hi > $main/notes.txt"
t redirect-new-dir ask "$main" "echo hi > newdir/sub/file.txt"
t redirect-glued ask "$main" "echo hi>notes.txt"
t cd-main-then-writer ask "$plain" "cd $main && git add CLAUDE.md"
t cd-semicolon ask "$plain" "cd $main; make tidy"
t cd-relative ask "$main/build" "cd .. && make tidy"
t cd-var-keeps-cwd ask "$main" 'cd "$WT" && make tidy'
t subshell ask "$main" 'echo $(make tidy)'
t loop ask "$main" 'for f in a b; do sed -i s/a/b/ $f; done'
t second-segment ask "$main" "git status && git add CLAUDE.md"
# Anything in the linked worktree, or without a profile, or outside a repo: none.
t wt-commit none "$wt" "git commit -m x"
t wt-add none "$wt" "git add CLAUDE.md"
t wt-pnpm none "$wt" "pnpm install"
t wt-redirect none "$wt" "echo hi > build/log.txt"
# A command too long to parse within the hook's timeout asks, even in a worktree; heredoc bodies don't count.
long=$(printf 'git status --short 2>&1; %.0s' $(seq 500))
t too-long ask "$wt" "$long"
t long-heredoc none "$wt" "cat <<'EOF'
$(printf 'git status --short\n%.0s' $(seq 1000))EOF"
# Over 100000 characters, heredoc bodies included, it asks before stripping them (strip_heredocs is slow too).
t too-long-heredoc ask "$wt" "cat <<'EOF' 2>&1
$(printf 'git status --short\n%.0s' $(seq 6000))EOF"
# One long line with a `<<` (here a here-string at its end) asks without scanning it for a heredoc: the scan grows
# with the square of the line's length, and one 98 KB line took 24 s, past the hook's timeout. A line at the
# 8000-character cap is still scanned, and passes. Both finish within a quarter of the timeout in settings.json.tmpl.
timeout=$(awk '/main-worktree-bash-guard\.sh/ { f = 1 } f && /"timeout"/ { gsub(/[^0-9]/, ""); print; exit }' \
    home/dot_claude/settings.json.tmpl)
[ -n "$timeout" ] || {
    echo "check-main-worktree-bash-guard: no timeout for the hook in home/dot_claude/settings.json.tmpl" >&2
    exit 1
}
# The budget is CPU time (user + sys of the hook and its children), not wall-clock: other agents' gates running in
# parallel stretched the wall time of these cases from about 1 s to 5-9 s at a load of 16 on 4 cores (#344). Their CPU
# time grew far less (at most 1.5 s at a load of 4, 2.1 s at 24: shared cores and clock speed), while a quadratic scan
# multiplies it (the mutation below). The hook's real timeout is wall-clock, so a quarter of it in CPU leaves the hook
# in time as long as it gets a quarter of a core: a load of about 16 runnable processes on a 4-core machine. Waiting
# that uses no CPU (a hung git call, a lock) doesn't show in CPU time, so the wall time is still bounded too, by the
# whole timeout, which load alone didn't come near (9.2 s at most at a load of 16).
cpu_mark() { times >"$fx/times.$1"; } # in this shell, not a $(...) subshell: its children's times start at zero
cpu_used() {                          # cpu_used <from> <to>: CPU seconds this shell's children used between two marks
    awk 'FNR == 2 { for (i = 1; i <= NF; i++) { split($i, a, "m"); s[FILENAME] += a[1] * 60 + a[2] } }
        END { printf "%.2f", s[ARGV[2]] - s[ARGV[1]] }' "$fx/times.$1" "$fx/times.$2"
}
timed() {                    # timed <t arguments>: t, and fail when the hook takes more CPU time than a quarter of its timeout, or more
    local used wall=$SECONDS # wall time than all of it ($SECONDS: whole seconds, no fork, bash 3.2 has it)
    cpu_mark start
    t "$@"
    cpu_mark end
    used=$(cpu_used start end)
    wall=$((SECONDS - wall))
    if awk -v u="$used" -v lim="$timeout" 'BEGIN { exit !(u > lim / 4) }'; then
        echo "FAIL $1: took $used s of CPU, over a quarter of the hook's ${timeout} s timeout" >&2
        fail=1
    fi
    if ((wall > timeout)); then
        echo "FAIL $1: took $wall s of wall time, over the hook's ${timeout} s timeout" >&2
        fail=1
    fi
}
fill=$(printf 'a %.0s' $(seq 50000))
timed long-line-herestring ask "$wt" "make lint ${fill:0:99980}<<<x"
timed cap-line-herestring none "$wt" "make lint ${fill:0:7985}<<<x"
# Findings repeat a directory: it is looked up once, and 33 distinct directories ask instead of 33 lookups.
rep() { # rep <unit> [tail]: sets $rep_cmd to the unit repeated, then the tail, just under the 8000 cap
    local u=$1 tail=${2:-}
    rep_cmd=''
    while ((${#rep_cmd} + ${#u} + ${#tail} <= 8000)); do rep_cmd+=$u; done
    rep_cmd+=$tail
}
# The tail's length depends on the fixture's path (TMPDIR): the fill leaves room for it.
rep 'x>b;' "git -C $main add -A"
rep_wt_main=$rep_cmd
rep 'x>/tmp/a;'
rep_tmp=$rep_cmd
timed cap-redirects-wt-then-main ask "$wt" "$rep_wt_main"
timed cap-redirects-tmp none "$main" "$rep_tmp"
for c in "$rep_wt_main" "$rep_tmp"; do
    ((${#c} <= 8000)) || {
        echo "FAIL cap-redirects: a built command is ${#c} characters, over the 8000 cap" >&2
        fail=1
    }
done
# One segment holding thousands of substitutions: opening and closing one must not copy the outer words (that took
# 23 s for `$(` and 35 s for a backtick at the cap). The write into main is the last word, so the segment is parsed
# whole before the finding; without it the same text finds nothing.
for u in 'a $(b) ' 'a `b` '; do
    rep "$u" " > $main/notes.txt"
    sub_main=$rep_cmd
    rep "$u" ' > /tmp/notes.txt'
    sub_tmp=$rep_cmd
    timed "cap-subst-one-segment-main ($u)" ask "$wt" "$sub_main"
    timed "cap-subst-one-segment-tmp ($u)" none "$wt" "$sub_tmp"
    for c in "$sub_main" "$sub_tmp"; do
        ((${#c} <= 8000 && ${#c} >= 7900)) || {
            echo "FAIL cap-subst-one-segment: a built command is ${#c} characters, not within 100 of the 8000 cap" >&2
            fail=1
        }
    done
done
# A cd costs no fork (#333): `(cd)` repeated is a subshell per unit, and a write into main at the end makes the whole
# text parse before the finding. The heredoc below keeps its `$(cd)(cd)` lines (unquoted delimiter), just under the
# 8000 cap once stripped, and is padded with empty lines that are dropped to just under 100000 characters: the shortest
# line, so the most turns per character (2.4 s before #358, against 1.2 s for `aaa` lines).
rep '(cd)' "; x>$main/notes.txt"
cd_main=$rep_cmd
rep '(cd)' '; x>/tmp/notes.txt'
cd_tmp=$rep_cmd
timed cap-subshell-cd-main ask "$wt" "$cd_main"
timed cap-subshell-cd-tmp none "$wt" "$cd_tmp"
# The timed budget is too loose to see a fork per cd come back (3 s at the cap, under the 5 s budget), and a wall
# time swings with the load of other agents' gates. CPU time does not: a cd costs no more than a plain word (about
# 0.9 times), and with a fork per cd it cost 2.3 to 3.6 times as much.
cpu() { # cpu <cmd>: print the CPU seconds (user + sys) the hook and its children take on the command
    local in TIMEFORMAT='%U %S'
    in=$(jq -c --arg c "$1" --arg d "$plain" '.cwd = $d | .tool_input.command = $c' "$template")
    { time bash "$hook" <<<"$in" >/dev/null 2>&1; } 2>&1 | awk '{ printf "%.3f", $1 + $2 }'
}
for pair in '(cd) (x)' 'cd; x;'; do
    rep "${pair% *}" ' x>/dev/null'
    with_cd=$(cpu "$rep_cmd")
    rep "${pair#* }" ' x>/dev/null'
    plain_cpu=$(cpu "$rep_cmd")
    if awk -v a="$with_cd" -v b="$plain_cpu" 'BEGIN { exit !(a > 1.5 * b) }'; then
        echo "FAIL cd-no-fork: '${pair% *}' at the cap took $with_cd s of CPU, over 1.5 times '${pair#* }' ($plain_cpu s): does a cd fork again?" >&2
        fail=1
    fi
done
hd_kept=''
while ((${#hd_kept} < 7900)); do hd_kept+=$'$(cd)(cd)\n'; done
hd_head=$'cat <<EOF x>/dev/null\n'
hd_pad=''
while ((${#hd_head} + ${#hd_kept} + ${#hd_pad} + 4 <= 99900)); do hd_pad+=$'\n'; done
hd_cmd=$hd_head$hd_kept${hd_pad}EOF
timed cap-heredoc-subst-cd none "$wt" "$hd_cmd"
# No heredoc: 100000 empty lines are text outside a body, and the strip must stop at the 8000 cap, not loop over them
# all (6.7 s before #358). The `>` lets the command pass the early filter. It asks for its length.
empty_lines=$'echo hi\n'
while ((${#empty_lines} < 99980)); do empty_lines+=$'\n'; done
empty_lines+='x>/dev/null'
timed cap-empty-lines-no-heredoc ask "$wt" "$empty_lines"
# A cost per heredoc must not grow with the rest of the text (#358): many heredocs at the 100000 cap, one shape per
# path of strip_heredocs. Each ends in a write, so the strip is the only thing that can stop it, and each asks, since
# the stripped text passes 8000 characters.
many_pad=$(printf 'a%.0s' $(seq 70))
many_unquoted='' # unquoted bodies over 64 characters with a `$(`: a grep fork per body made 570 of them 2.2 s
while ((${#many_unquoted} < 99000)); do many_unquoted+=$'cat <<E\n'$many_pad$'\n$(cd)\nE\n'; done
many_unquoted+='x>/dev/null'
many_dash='' # `<<-` heredocs, then empty lines: each one read the whole rest of the text (4.5 s)
for _ in $(seq 1300); do many_dash+=$'cat <<-E\n\tE\n'; done
while ((${#many_dash} < 99900)); do many_dash+=$'\n'; done
many_dash+='x>/dev/null'
many_small=''
while ((${#many_small} < 99900)); do many_small+=$'cat <<E\nE\n'; done
many_small+='x>/dev/null'
timed cap-many-unquoted-heredocs ask "$wt" "$many_unquoted"
timed cap-many-dash-heredocs ask "$wt" "$many_dash"
timed cap-many-small-heredocs ask "$wt" "$many_small"
for c in "$many_unquoted" "$many_dash" "$many_small"; do
    ((${#c} <= 100000 && ${#c} >= 99000)) || {
        echo "FAIL cap-many-heredocs: a built command is ${#c} characters, not within 1000 of the 100000 cap" >&2
        fail=1
    }
done
for c in "$cd_main" "$cd_tmp"; do
    ((${#c} <= 8000 && ${#c} >= 7900)) || {
        echo "FAIL cap-subshell-cd: a built command is ${#c} characters, not within 100 of the 8000 cap" >&2
        fail=1
    }
done
((${#hd_cmd} <= 100000 && ${#hd_cmd} >= 99900 && ${#hd_kept} >= 7900 && ${#hd_kept} + ${#hd_head} <= 8000)) || {
    echo "FAIL cap-heredoc-subst-cd: the built command is ${#hd_cmd} characters (${#hd_kept} kept), not within 100 of the caps" >&2
    fail=1
}
# Mutation: a copy of the hook that scans the command quadratically (the shape of #329 and #309) must fail timed at
# the cap, with a message that names the case, the CPU time and the limit. One scan costs 0.4-1 s, and its CPU time
# swings with the load too (shared cores, clock speed), so the mutant repeats it until its own CPU time passes 1.5
# times the limit: about 9 s on any machine, instead of a fixed count that a faster CPU would bring under the limit.
mkdir -p "$fx/mutant"
cp "$(dirname "$hook")/main-worktree-lib.sh" "$fx/mutant/"
awk -v lim="$timeout" '{ print } /^\[\[ -n \$cmd \]\] \|\| exit 0$/ {
    print "while :; do"
    print "    for ((i = 0; i < ${#cmd}; i += 100)); do for ((j = 0; j < i; j++)); do :; done; done"
    print "    times >\"$MUTANT_TIMES\""
    print "    awk -v lim=" lim " '\''NR == 1 { split($1, u, \"m\"); split($2, s, \"m\"); exit !(u[1] * 60 + u[2] + s[1] * 60 + s[2] > lim * 1.5 / 4) }'\'' \"$MUTANT_TIMES\" && break"
    print "done"
    n++ }
    END { exit n != 1 }' "$hook" >"$fx/mutant/hook.sh" || {
    echo "FAIL mutant-quadratic: the hook has no single '[[ -n \$cmd ]] || exit 0' line to put the scan after" >&2
    fail=1
}
mutant_out=$(fail=0 && t_hook=$fx/mutant/hook.sh && timed mutant-quadratic none "$wt" "make lint ${fill:0:7985}<<<x" MUTANT_TIMES="$fx/mutant/times" 2>&1 && echo "fail=$fail")
if grep -Eq "^FAIL mutant-quadratic: took [0-9.]+ s of CPU, over a quarter of the hook's $timeout s timeout$" <<<"$mutant_out" \
    && grep -q '^fail=1$' <<<"$mutant_out"; then
    echo "ok   mutant-quadratic"
else
    echo "FAIL mutant-quadratic: timed did not fail a hook with a quadratic scan: $mutant_out" >&2
    fail=1
fi
# Mutation: a hook that waits without using CPU fails the wall-time bound. The timeout is lowered to 2 s for this case
# only, so the 3.5 s sleep costs less than a sleep past the real one would.
awk '{ print } /^\[\[ -n \$cmd \]\] \|\| exit 0$/ { print "sleep 3.5"; n++ } END { exit n != 1 }' "$hook" \
    >"$fx/mutant/sleep.sh" || {
    echo "FAIL mutant-sleep: the hook has no single '[[ -n \$cmd ]] || exit 0' line to put the sleep after" >&2
    fail=1
}
mutant_out=$(fail=0 && timeout=2 && t_hook=$fx/mutant/sleep.sh && timed mutant-sleep none "$wt" "make lint" 2>&1 && echo "fail=$fail")
if grep -Eq "^FAIL mutant-sleep: took [0-9]+ s of wall time, over the hook's 2 s timeout$" <<<"$mutant_out" \
    && grep -q '^fail=1$' <<<"$mutant_out"; then
    echo "ok   mutant-sleep"
else
    echo "FAIL mutant-sleep: timed did not fail a hook that sleeps past its timeout: $mutant_out" >&2
    fail=1
fi
# The worst case under each cap combines both costs (#308): 32 lookups that each run every git call and the profile
# grep (distinct directories of the main checkout of a repo without a profile, the costliest lookup; 32 is the most the
# lookup cap allows), then the slowest parse shape for the rest:
# `(cd)` on one line under 8000; under 100000, an unquoted heredoc whose kept `$(cd)(cd)` lines fill the 8000 the
# strip leaves, padded with dropped empty lines. Each has a twin with a 33rd directory that must ask, so a change that
# merged the 32 lookups into one (a cd leaking out of its subshell) fails instead of timing nothing.
redirs() { # redirs <n>: sets $redirs_cmd to redirects into n distinct directories of $np
    local n
    redirs_cmd=''
    for n in $(seq "$1"); do
        mkdir -p "$np/w$n"
        redirs_cmd+="x>w$n/f;"
    done
}
worst_heredoc() { # worst_heredoc <redirects>: sets $wh_cmd, $wh_stripped (the kept length) for the 100000 cap
    local head kept='' pad=''
    head="cat <<EOF x>/dev/null; $1"$'\n'
    while ((${#head} + ${#kept} + 10 <= 8000)); do kept+=$'$(cd)(cd)\n'; done
    while ((${#head} + ${#kept} + ${#pad} + 1 + 3 <= 100000)); do pad+=$'\n'; done
    wh_cmd=$head$kept${pad}EOF
    wh_stripped=$((${#head} + ${#kept}))
}
for n in 32 33; do
    redirs "$n"
    rep '(cd)' "; $redirs_cmd"
    worst_parse=$rep_cmd
    worst_heredoc "$redirs_cmd"
    lens_ok=1
    ((${#worst_parse} <= 8000 && ${#worst_parse} >= 7900 && ${#wh_cmd} <= 100000 && ${#wh_cmd} >= 99900)) || lens_ok=0
    ((wh_stripped <= 8000 && wh_stripped >= 7900)) || lens_ok=0
    ((lens_ok)) || {
        echo "FAIL cap-worst ($n): built ${#worst_parse} and ${#wh_cmd} characters (${wh_stripped} kept), not within 100 of the caps" >&2
        fail=1
    }
    want=none
    ((n == 32)) || want=ask
    timed "cap-worst-parse ($n dirs)" "$want" "$np" "$worst_parse"
    timed "cap-worst-heredoc ($n dirs)" "$want" "$np" "$wh_cmd"
done
lk=''
for n in $(seq 33); do
    mkdir -p "$plain/d$n"
    if ((n == 33)); then
        t lookups-33 ask "$plain" "$lk echo > $plain/d$n/f"
    elif ((n == 32)); then
        lk="$lk echo > $plain/d$n/f;"
        t lookups-32 none "$plain" "$lk"
    else
        lk="$lk echo > $plain/d$n/f;"
    fi
done
# A directory whose name holds a newline and then the main checkout's path must not make the main checkout look
# already checked.
nl_dir="$plain/x"$'\n'"$main"
mkdir -p "$nl_dir"
t lookups-newline-name ask "$plain" "echo > \"$nl_dir/f\"; echo hi > $main/notes.txt"
# Nor may such a name match two remembered entries: the main checkout of a git-flow repo at "<plain/y><NL><np>",
# after $plain/y and $np were found not to be one.
nl_repo="$plain/y"$'\n'"$np"
mkdir -p "$plain/y" "$nl_repo"
g "$nl_repo" init -q -b main
cp "$main/CLAUDE.md" "$nl_repo/CLAUDE.md"
t lookups-newline-two-entries ask "$plain" "echo > $plain/y/f; echo > $np/f; echo hi > \"$nl_repo/f\""
t wt-redirect-abs none "$main" "echo hi > $wt/build/log.txt"
t wt-redirect-in-main-cwd none "$main" "echo hi > .claude/worktrees/1-issue/notes.txt"
t cd-wt-make none "$main" "cd $wt && make tidy"
t cd-wt-chain none "$main" "cd $wt && git add CLAUDE.md && git commit -m x"
t cd-wt-semicolon none "$main" "cd $wt; sed -i s/a/b/ CLAUDE.md"
t cd-wt-relative none "$main" "cd .claude/worktrees/1-issue && make tidy"
t git-C-wt-add none "$main" "git -C $wt add CLAUDE.md"
t git-C-wt-commit none "$main" "git -C $wt commit -m x"
t git-C-relative-wt none "$main" "git -C .claude/worktrees/1-issue add CLAUDE.md"
t make-C-wt none "$main" "make -C $wt tidy"
t noprofile-commit none "$np" "git commit -m x"
t noprofile-pnpm none "$np" "pnpm install"
t noprofile-redirect none "$np" "echo hi > notes.txt"
t plain-pnpm none "$plain" "pnpm install"
t plain-commit none "$plain" "git commit -m x"
t nonexistent-cwd none "$fx/missing" "git add x"
t cd-plain none "$main" "cd $plain && pnpm install"
# Read-only and harmless commands in the main checkout: none.
t ro-status none "$main" "git status --short"
t ro-log none "$main" "git log --oneline origin/main..HEAD"
t ro-log-format none "$main" "git log -8 --format='%h %s%n%b' | grep -nE '^[0-9a-f]{7} |#8[0-9]|#9[0-9]'"
t ro-diff none "$main" "git diff --stat HEAD...origin/main | tail -5"
t ro-diff-three none "$main" "git diff origin/main...227-agent-rules; git log -1 --format=%B 227-agent-rules"
t ro-rtk-status none "$main" "rtk git status --short"
t ro-rtk-log none "$main" "rtk git log -1 --oneline && rtk git status --short"
t ro-git-C none "$main" "git -C $main log -1 --oneline"
t ro-git-C-show none "$main" "git -C ../206-makefile-go-tests-dev show --stat HEAD; git -C ../206-makefile-go-tests-dev diff origin/main...HEAD"
t ro-worktree-add none "$main" "git -C $main worktree add -b 5-x .claude/worktrees/5-x origin/main"
t ro-worktree-list none "$main" "git worktree list"
t ro-stderr-head none "$main" "tea issues 177 --comments 2>&1 | head -100"
t ro-tea none "$main" "tea issues 242 2>&1; tea issues 242 --comments 2>&1 | tail -30"
t ro-glab none "$main" "glab issue list --search solicitud -F details 2>&1 | head -20"
t ro-glab-merge none "$main" "glab mr merge 596 --yes 2>&1 | grep -v \"Update available\""
t ro-glab-json none "$main" "glab mr view 597 -F json 2>/dev/null | jq -r '.state, .merge_commit_sha // .sha'"
t ro-devnull none "$main" "ls .git/sequencer 2>/dev/null; ls .git/hooks/pre-commit"
t ro-devnull-both none "$main" "git fetch origin >/dev/null 2>&1"
t ro-dup none "$main" "echo oops >&2"
t ro-grep none "$main" "grep -n 'git commit' README.md"
t ro-quoted-redirect none "$main" "echo 'a > b' && rg \"x > y\" ."
t ro-quoted-writer none "$main" "echo 'make tidy' \"git add\""
t ro-comment none "$main" "ls # make tidy"
t ro-sed-n none "$main" "sed -n 29,36p build/pr.md"
t ro-sed-e none "$main" "sed -e s/a/b/ CLAUDE.md"
t ro-sed-heredoc-body none "$main" $'cat <<\'EOF\'\nsed -i x y\ngit add z\n> file\nEOF\nls'
t ro-redirect-tmp none "$main" "echo hi > /tmp/x.txt"
t ro-redirect-outside none "$main" "echo hi > $plain/x.txt"
t redirect-var-cwd ask "$main" 'echo hi > "$OUT/x.txt"'
t ro-rg none "$main" "rg -n pnpm ."
t ro-cd none "$main" "cd $main/build && ls"
t ro-uvx-word none "$main" "echo review"
t ro-here-string none "$main" "cat <<<x"
t ro-make-lint none "$main" "make lint"
t ro-make-audit none "$main" "make audit 2>&1 | tail -20"
t ro-git-worktree-add none "$main" "git worktree add x"
t ro-empty none "$main" ""
# Review findings: substitutions in double quotes, heredoc edge cases, directories that don't exist yet, cd in a
# subshell, more make goals and package managers, sed -i operands, `>& file`.
t dq-subst ask "$main" 'res="$(pnpm install 2>&1)"'
t dq-backtick ask "$main" 'res="`pnpm install`"; echo done'
t dq-subst-then-text ask "$main" 'echo "a $(make tidy) b"'
t dq-subst-readonly none "$main" 'echo "now: $(date) and $(git status --short)"'
t dq-subst-wt none "$main" "echo \"\$(cd $wt && pnpm install)\""
t heredoc-dash-delim none "$main" $'cat <<\'END-OF\'\nsed -i x y\nEND-OF\nls'
t heredoc-dot-delim none "$main" $'cat <<EOF.\nsed -i x y\nEOF.\nls'
t heredoc-in-quotes ask "$main" $'echo "use <<EOF heredocs"\ngit add CLAUDE.md'
t heredoc-unclosed ask "$main" $'cat <<EOF\ngit add CLAUDE.md'
t heredoc-in-comment ask "$main" $'ls # <<EOF\ngit add CLAUDE.md'
t heredoc-arith ask "$main" $'echo $((1<<3))\ngit add CLAUDE.md'
t heredoc-herestring ask "$main" $'cat <<<EOF\ngit add CLAUDE.md'
t heredoc-tab-dash none "$main" $'cat <<-EOF\n\tsed -i x y\n\tEOF\nls'
t mkdir-cd-new-dir ask "$main" "mkdir -p pkg && cd pkg && npm init -y"
t new-dir-wt none "$wt" "mkdir -p pkg && cd pkg && npm init -y"
t git-C-new-dir ask "$main" "git -C newdir add x"
t cd-dash ask "$main" "cd - && make tidy"
t cd-option ask "$main" "cd -x $wt && make tidy"
t subshell-cd-leak ask "$main" "(cd $wt && make tidy); git add -A"
t subshell-cd-inside none "$main" "(cd $wt && make tidy)"
t subst-cd-leak ask "$main" "echo \$(cd $wt && ls); make tidy"
t make-sub-tidy ask "$main" "make python/tidy"
t make-updatedep ask "$main" "make updatedep"
t make-sub-updatedep ask "$main" "make go/updatedep"
t make-init none "$main" "make init"
t yarn ask "$main" "yarn install"
t bun ask "$main" "bun install"
t bunx ask "$main" "bunx prettier ."
t sed-abs-main-from-wt ask "$wt" "sed -i s/a/b/ $main/CLAUDE.md"
t sed-abs-wt-from-main none "$main" "sed -i s/a/b/ $wt/CLAUDE.md"
t sed-abs-wt-from-main-e none "$main" "sed -i -e s/a/b/ $wt/CLAUDE.md"
t sed-abs-tmp-from-main none "$main" "sed -i s/a/b/ /tmp/x.txt"
t sed-abs-and-rel ask "$main" "sed -i s/a/b/ $wt/CLAUDE.md CLAUDE.md"
t sed-tilde ask "$plain" "sed -i s/a/b/ ~/x.txt" HOME="$main"
t redirect-amp-space ask "$main" "make lint >& lint.log"
t redirect-amp-space-tmp none "$main" "make lint >& /tmp/lint.log"
# Second review: a heredoc inside "$(...)", a substitution inside a word, a sed operand that can't be resolved.
t dq-heredoc-apostrophe ask "$main" $'gh issue create --body "$(cat <<\'EOF\'\nDon\'t do it\nEOF\n)" && make tidy'
t dq-heredoc-backticks none "$main" $'gh issue create --body "$(cat <<\'EOF\'\nRun \\`make tidy\\` first\nEOF\n)"'
t dq-heredoc-commit ask "$main" $'git commit -m "$(cat <<\'EOF\'\nfix(x): y\n\nRun `make tidy`\nEOF\n)"'
t subst-in-assignment ask "$main" 'VERSION="$(git describe)" pnpm install'
t subst-git-C ask "$main" 'git -C "$(pwd)" add x'
t subst-git-C-bare ask "$main" 'git -C $(pwd) add x'
t subst-git-C-backtick ask "$main" 'git -C `pwd` add x'
t subst-in-assignment-wt none "$wt" 'VERSION="$(git describe)" pnpm install'
t subst-inner-writer ask "$main" 'echo "x" "$(git add x)" y'
t subst-outer-words-kept ask "$main" 'make "$(echo a)" tidy'
t sed-operand-var ask "$main" 'sed -i s/a/b/ ~/x/$r/CLAUDE.md'
t sed-operand-var-wt none "$wt" 'sed -i s/a/b/ ~/x/$r/CLAUDE.md'
t redirect-var-still-passes none "$main" 'echo hi > ~/x/$r/f.txt'
# Third review: unquoted heredoc bodies run substitutions; a redirect target with a variable is judged by its prefix.
t heredoc-unquoted-subst ask "$main" $'echo "$(cat <<EOF\n$(make tidy)\nEOF\n)"'
t heredoc-unquoted-redirect-subst ask "$main" $'cat <<EOF > /tmp/x\n$(git add .)\nEOF'
t heredoc-quoted-redirect-subst none "$main" $'cat <<\'EOF\' > /tmp/x\n$(git add .)\nEOF'
t heredoc-dquoted-subst none "$main" $'cat <<"EOF" > /tmp/x\n$(git add .)\nEOF'
t heredoc-backslash-subst none "$main" $'cat <<\\EOF > /tmp/x\n$(git add .)\nEOF'
t heredoc-unquoted-plain none "$main" $'cat <<EOF > /tmp/x\na > b\nsed -i x y\nEOF'
t heredoc-unquoted-backtick ask "$main" $'cat <<EOF > /tmp/x\n`make tidy`\nEOF'
t redirect-subst-prefix ask "$main" 'echo x > "$(pwd)/CLAUDE.md"'
t redirect-subst-prefix-wt none "$wt" 'echo x > "$(pwd)/f"'
t redirect-tmp-var none "$main" 'echo x > /tmp/$r/f.txt'
t redirect-abs-prefix-var ask "$plain" "echo x > $main/\$r/f.txt"
t redirect-rel-prefix-var ask "$main" 'echo x > build/$r/f.txt'
# The escape hatch.
t escape-hatch none "$main" "git commit -m x" GIT_FLOW_MAIN_WORKTREE=1
t escape-hatch-pnpm none "$main" "corepack use pnpm@12.21.0" GIT_FLOW_MAIN_WORKTREE=1

# A hook that fails mid-way asks: bad JSON, a failing git.
check bad-input ask "$hook" 'git commit {' X=1
check not-an-object ask "$hook" '[1,2' X=1
check git-fails ask "$hook" "$(jq -c --arg d "$main" '.cwd = $d | .tool_input.command = "git commit -m x"' "$template")" PATH="$fx/stubbin:$PATH"
check no-cwd ask "$hook" "$(jq -c '.cwd = "" | .tool_input.command = "git commit -m x"' "$template")" X=1
# With git failing, a command that writes nothing still passes (the hook runs git only for a writer).
check git-fails-readonly none "$hook" "$(jq -c --arg d "$main" '.cwd = $d | .tool_input.command = "git status"' "$template")" PATH="$fx/stubbin:$PATH"

# The Edit/Write guard on the shared detection: deny in the main checkout, none in a worktree or without a profile.
e() { # e <name> <deny|none> <file>
    check "$1" "$2" "$edit_hook" "$(jq -nc --arg f "$3" --arg d "$main" '{tool_name: "Edit", cwd: $d, tool_input: {file_path: $f}}')" X=1
}
e edit-main deny "$main/CLAUDE.md"
e edit-main-new-dir deny "$main/new/dir/file.md"
e edit-worktree none "$wt/CLAUDE.md"
e edit-noprofile none "$np/CLAUDE.md"
e edit-plain none "$plain/file.md"
e edit-outside none "/tmp/main-worktree-bash-guard-nothing.md"
check edit-escape none "$edit_hook" "$(jq -nc --arg f "$main/CLAUDE.md" '{tool_input: {file_path: $f}}')" GIT_FLOW_MAIN_WORKTREE=1
out=$(jq -nc --arg f "$main/CLAUDE.md" '{tool_input: {file_path: $f}}' | bash "$edit_hook")
if grep -q 'worktree add -b <issue>-<slug> .claude/worktrees/<issue>-<slug> origin/main' <<<"$out"; then
    echo "ok   edit-deny-message"
else
    echo "FAIL edit-deny-message: $out" >&2
    fail=1
fi

[ $fail -eq 0 ] || exit 1
