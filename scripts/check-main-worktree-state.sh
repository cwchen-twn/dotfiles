#!/usr/bin/env bash
# The main-worktree-state hook reports a Bash command that changed the main checkout of a git-flow repo, and stays
# silent otherwise. Each case builds a scratch repo (a Git profile CLAUDE.md, an origin, a linked worktree under
# .claude/worktrees/) outside any git repo, then runs Pre, the real command and Post, with the hook JSON built by jq.
# A mutant of the hook whose compare never finds a change must fail the suite.
#   scripts/check-main-worktree-state.sh [path to the hook]
# shellcheck disable=SC2086,SC2016 # $extra_env is a word list; the jq tests and the mutant's sed hold literal $ and `
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

hook=${1:-home/dot_claude/hooks/executable_main-worktree-state.sh}
for f in "$hook" "$(dirname "$hook")/main-worktree-lib.sh"; do
    [[ -f $f ]] || { echo "check-main-worktree-state: $f is not a file" >&2 && exit 1; }
done
command -v jq >/dev/null || { echo "check-main-worktree-state: jq is missing" >&2 && exit 1; }
hook=$(cd "$(dirname "$hook")" && pwd)/$(basename "$hook")

fx=$(mktemp -d "${TMPDIR:-/tmp}/main-worktree-state.XXXXXX")
trap 'rm -rf "$fx"' EXIT
if git -C "$fx" rev-parse --git-dir >/dev/null 2>&1; then
    echo "check-main-worktree-state: the fixture dir $fx is inside a git repo; set TMPDIR to a dir outside one" >&2
    exit 1
fi
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export XDG_RUNTIME_DIR=$fx/run CLAUDE_HARNESS_LOG_DIR=$fx/harness-log # the hook logs its report: never into the real state dir
mkdir -p "$fx/run"
repo=$fx/repo wt=$fx/repo/.claude/worktrees/wt scratch=$fx/scratch
extra_env=
fails=0
bg=false post_cwd=

mkrepo() { # mkrepo [noprofile]
    rm -rf "$repo" "$fx/repoB" "$fx/origin.git" "$fx/other" "$scratch" "$fx/run/"*
    mkdir -p "$scratch"
    git init -q --bare -b main "$fx/origin.git"
    git init -q -b main "$repo"
    if [[ ${1:-} == noprofile ]]; then echo "# notes" >"$repo/CLAUDE.md"; else printf '# x\n\n## Git profile\n\ndefault-branch: main\n' >"$repo/CLAUDE.md"; fi
    echo base >"$repo/README"
    printf '.claude/\n' >"$repo/.git/info/exclude"
    git -C "$repo" add -A
    git -C "$repo" commit -q -m init
    git -C "$repo" remote add origin "$fx/origin.git"
    git -C "$repo" push -q origin main
    git -C "$repo" worktree add -q -b wt "$wt"
}

hookjson() { # hookjson <event> <id> <cwd>
    jq -n --arg ev "$1" --arg id "$2" --arg cwd "$3" --argjson bg "$bg" \
        '{hook_event_name: $ev, tool_use_id: $id, tool_name: "Bash", cwd: $cwd, tool_input: {command: "x", run_in_background: $bg}}'
}
# A here-string, not a pipe: the escape hatch exits before reading stdin, and a pipe's writer then dies of SIGPIPE
# (141 under pipefail) whenever it writes after the hook has exited (#394).
run_hook() {
    local j
    j=$(hookjson "$1" "$2" "$3")
    env $extra_env "$hook" <<<"$j"
}

# check <name> <silent|reported> <cwd> <command> [post event] [jq test on the output]
check() {
    local name=$1 want=$2 cwd=$3 cmd=$4 event=${5:-PostToolUse} test=${6:-true} out
    run_hook PreToolUse "toolu_$name" "$cwd" >/dev/null
    (cd "$cwd" && bash -c "$cmd") >/dev/null 2>&1 || true
    out=$(run_hook "$event" "toolu_$name" "${post_cwd:-$cwd}")
    verdict "$name" "$want" "$out" "$event" "$test"
}
verdict() {
    local name=$1 want=$2 out=$3 event=$4 test=$5
    if [[ $want == silent && -z $out ]]; then return 0; fi
    if [[ $want == reported ]] && jq -e --arg ev "$event" ".hookSpecificOutput | .hookEventName == \$ev and (.additionalContext | $test)" <<<"$out" >/dev/null 2>&1; then
        return 0
    fi
    echo "FAIL $name: wanted $want, got: ${out:-nothing}" >&2
    fails=$((fails + 1))
}

suite() {
    fails=0
    mkrepo
    check write-main reported "$repo" 'echo x > f' PostToolUse 'contains("`f`") and contains("'"$repo"'")'
    mkrepo
    check write-worktree silent "$wt" 'echo x > f'
    mkrepo
    check write-scratch silent "$repo" "echo x > $scratch/f"
    mkrepo
    check write-main-from-worktree reported "$wt" 'echo x > ../../../f'
    mkrepo
    check switch-branch reported "$repo" 'git switch -qc foo' PostToolUse 'contains("main -> foo")'
    mkrepo
    echo wip >"$repo/f"
    check dirty-readonly silent "$repo" 'ls; git status'
    mkrepo
    echo wip >"$repo/f"
    check dirty-rewrite reported "$repo" 'echo more > f'
    mkrepo
    check remove-tracked reported "$repo" 'rm README' PostToolUse 'contains("`README`")'
    mkrepo
    git clone -q "$fx/origin.git" "$fx/other"
    echo more >"$fx/other/README"
    git -C "$fx/other" commit -qam more
    git -C "$fx/other" push -q origin main
    check pull-ff silent "$repo" 'git pull -q --ff-only'
    mkrepo noprofile
    check no-profile silent "$repo" 'echo x > f'
    mkrepo
    extra_env=GIT_FLOW_MAIN_WORKTREE=1
    check escape-hatch silent "$repo" 'echo x > f'
    extra_env=
    mkrepo
    out=$(run_hook PostToolUse toolu_nosnap "$repo")
    verdict no-snapshot-clean silent "$out" PostToolUse true
    echo x >"$repo/f"
    out=$(run_hook PostToolUse toolu_nosnap2 "$repo")
    verdict no-snapshot-dirty silent "$out" PostToolUse true
    mkrepo
    echo x >"$repo/f"
    mkdir -p "$fx/run/claude-main-worktree-state-$(id -u)"
    printf '{"top": ' >"$fx/run/claude-main-worktree-state-$(id -u)/toolu_partial.json"
    out=$(run_hook PostToolUse toolu_partial "$repo")
    verdict partial-snapshot reported "$out" PostToolUse 'contains("check failed (unreadable snapshot)")'
    mkrepo
    echo x >"$repo/f"
    mkdir -p "$fx/fakebin"
    printf '#!/bin/sh\ncase " $* " in *" hash-object "*) exit 1;; esac\nexec %s "$@"\n' "$(command -v git)" >"$fx/fakebin/git"
    chmod +x "$fx/fakebin/git"
    PATH=$fx/fakebin:$PATH run_hook PreToolUse toolu_prefail "$repo" >/dev/null 2>&1
    out=$(run_hook PostToolUse toolu_prefail "$repo")
    verdict pre-fails reported "$out" PostToolUse 'contains("check failed (line")'
    mkrepo
    mkdir "$repo/big"
    (cd "$repo/big" && seq 1 3000 | xargs touch)
    SECONDS=0
    check big-tree reported "$repo" 'echo x >> README' PostToolUse 'contains("`README`")'
    ((SECONDS <= 5)) || { echo "FAIL big-tree: Pre and Post took ${SECONDS}s" >&2 && fails=$((fails + 1)); }
    mkrepo
    check commit-and-push reported "$repo" 'echo x > f && git add f && git commit -qm x && git push -q origin main' PostToolUse 'contains("HEAD:")'
    mkrepo
    local state_dir
    state_dir=$fx/run/claude-main-worktree-state-$(id -u)
    mkdir -p "$fx/elsewhere"
    ln -s "$fx/elsewhere" "$state_dir"
    check symlinked-state-dir silent "$repo" 'echo x > f'
    if [[ -n $(find "$fx/elsewhere" -type f) ]]; then
        echo "FAIL symlinked-state-dir: a file was written through the symlink" >&2
        fails=$((fails + 1))
    fi
    mkrepo
    check commit-main reported "$repo" 'echo x > f && git add -A && git commit -qm x' PostToolUse 'contains("HEAD:")'
    mkrepo
    git -C "$repo" commit -q --allow-empty -m two
    check reset-hard reported "$repo" 'git reset -q --hard HEAD~1' PostToolUse 'contains("HEAD:")'
    mkrepo
    mkdir "$fx/repoB"
    git -C "$fx/repoB" init -q -b main
    printf '## Git profile\n' >"$fx/repoB/CLAUDE.md"
    echo dirty >"$fx/repoB/f"
    post_cwd=$fx/repoB
    check cwd-other-repo-silent silent "$wt" "echo x > $scratch/g"
    check cwd-other-repo-reported reported "$wt" 'echo x > ../../../f' PostToolUse 'contains("`f`") and contains("'"$repo"'")'
    post_cwd=
    mkrepo
    echo q >"$repo/\"q"
    check quote-path reported "$repo" 'echo x > g' PostToolUse 'contains("`g`") and (contains("check failed") | not)'
    mkrepo
    echo mod >>"$repo/README"
    check discard reported "$repo" 'git checkout -- README' PostToolUse 'contains("Discarded or committed: `README`")'
    mkrepo
    mkdir "$repo/d"
    echo old >"$repo/d/old"
    check untracked-dir reported "$repo" 'echo x > d/new' PostToolUse 'contains("`d/new`")'
    mkrepo
    bg=true
    check background silent "$repo" 'echo x > f'
    bg=false
    mkrepo
    check failure-event reported "$repo" 'echo x > f; false' PostToolUseFailure
    mkrepo
    run_hook PreToolUse '../x' "$repo" >/dev/null
    if [[ -e $fx/run/x.json || -n $(find "$fx/run" -type f 2>/dev/null) ]]; then
        echo "FAIL hostile-id: a snapshot file was written" >&2
        fails=$((fails + 1))
    fi
}

# A path with a newline and a quote is reported intact.
check_odd() {
    mkrepo
    local odd=$'n\n"q' out
    run_hook PreToolUse toolu_odd "$repo" >/dev/null
    (cd "$repo" && printf x >"$odd")
    out=$(run_hook PostToolUse toolu_odd "$repo")
    if ! jq -e --arg p "$odd" '.hookSpecificOutput.additionalContext | contains($p)' <<<"$out" >/dev/null 2>&1; then
        echo "FAIL odd-path: wanted the path intact, got: ${out:-nothing}" >&2
        fails=$((fails + 1))
    fi
}

suite_all() {
    suite
    check_odd
}

suite_all
((fails == 0)) || { echo "check-main-worktree-state: $fails case(s) failed" >&2 && exit 1; }

# The mutant: a compare that never finds a change must fail the suite.
mut=$fx/mutant
mkdir -p "$mut"
cp "$hook" "$mut/executable_main-worktree-state.sh"
cp "$(dirname "$hook")/main-worktree-lib.sh" "$mut/"
sed 's/| select((\$paths | length) > 0 or .*\$hm)/| select(false)/' "$mut/executable_main-worktree-state.sh" >"$mut/m.sh"
cmp -s "$mut/m.sh" "$mut/executable_main-worktree-state.sh" && {
    echo "check-main-worktree-state: the mutant sed matched nothing" >&2
    exit 1
}
chmod +x "$mut/m.sh"
hook=$mut/m.sh
suite_all 2>/dev/null
((fails > 0)) || { echo "check-main-worktree-state: the mutant passed the suite" >&2 && exit 1; }
echo "check-main-worktree-state: ok"
