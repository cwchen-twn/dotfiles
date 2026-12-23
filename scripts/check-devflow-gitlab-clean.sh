#!/usr/bin/env bash
# devflow clean, --list and --prune on a GitLab origin: which MR decides a branch's fate, and that work is never lost.
# Part of `make test/devflow-gitlab`.
#   scripts/check-devflow-gitlab-clean.sh [path to devflow]
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the harness reads the variables
set -euo pipefail

# shellcheck source=scripts/devflow-gitlab-lib.sh
. "$(dirname "$0")/devflow-gitlab-lib.sh"

# -- clean --
heads() { echo "GET $P/merge_requests?state=all&source_branch=$1&order_by=created_at&sort=desc&per_page=100&page=1"; }
q_heads=$(heads 2-first-change)
listed() { # listed <name> <change to d[0]>: the branch's MRs, as the source_branch filter lists them
    vary "$1.json" mr-list-src.json "$2"
}
clean_case() { # clean_case <case> <want status> <want last line> <routes> <requests> <devflow args...>
    local name=$1 want=$2 last=$3 routes=$4 reqs=$5
    shift 5
    mk "$name"
    mkbranch 2-first-change
    [ "${landed:-}" = "" ] || server_merge "$landed" 2-first-change
    [ "${pushed:-}" = "" ] || git -C "$repo" push -q origin 2-first-change
    tip=$(git -C "$repo" rev-parse 2-first-change)
    listed "$name" "d[0].update(${mr:-})"
    [ "${at_tip:-}" = "" ] || listed "$name" "d[0].update(${mr:-}); d[0]['sha'] = '$tip'"
    ROUTES="$r_user
$r_notes
$r_put
${routes:-$q_heads 200 $v/$name.json}"
    t "$name" "$want" "$last" "$reqs" -- clean "$@"
}
wrote="$q_user
$q_notes
$q_issue
$q_put"
r_none="$q_heads 200 notes-empty.json"
lose="devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)"

mr='state="opened"'
clean_case clean-list-open 0 "2-first-change  *  PR #1 open" "" "$q_heads" --list
clean_case clean-open 1 "devflow: PR #1 of 2-first-change is still open: close it first" "" "$q_heads" 2
kept clean-open
mr='state="locked"' # still merging
clean_case clean-locked 1 "devflow: PR #1 of 2-first-change is still open: close it first" "" "$q_heads" 2
kept clean-locked
mr='state="merged"'
clean_case clean-list-merged 0 "2-first-change  *  PR #1 merged" "" "$q_heads" --list
mr='state="opened", source_project_id=1099' # a fork's MR from a branch of the same name
clean_case clean-list-fork 0 "2-first-change  *  no PR" "" "$q_heads" --list
clean_case clean-list-none 0 "2-first-change  *  no PR" "$r_none" "$q_heads" --list

mk clean-list-two # one request per branch, and each branch gets its own MR
mkbranch 2-first-change
mkbranch 3-other
listed clean-list-two 'd[0].update(state="closed")'
ROUTES="$q_heads 200 $v/clean-list-two.json
$(heads 3-other) 200 notes-empty.json"
t clean-list-two 0 "3-other  *  no PR" "$(printf '%s\n' "$q_heads" "$(heads 3-other)")" -- clean --list
says clean-list-two "PR #1 closed unmerged"

listed clean-older 'd[0].update(state="closed")'
listed clean-older-open 'd[0].update(state="opened", iid=7)'
mk clean-list-older-open # an older MR of the branch, on the second page, is still open
mkbranch 2-first-change
ROUTES="$q_heads 200 $v/clean-older.json 2
${q_heads%1}2 200 $v/clean-older-open.json"
t clean-list-older-open 0 "2-first-change  *  PR #7 open" "$q_heads
${q_heads%1}2" -- clean --list

# merged: the steps after a merge
landed=ff
mr='state="merged"'
S2=$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))[0]["sha"])' "$G/mr-list-src.json")
clean_case clean-merged 0 "$S2" "$r_issue
$q_heads 200 $v/clean-merged.json" "$q_heads
$wrote" 2
gone clean-merged
landed=other
clean_case clean-merged-plus 1 "devflow: merged as $S2, but git cherry shows 1 patch(es) of 2-first-change not on origin/main (+ *): nothing was removed" "$r_issue
$q_heads 200 $v/clean-merged-plus.json" "$q_heads
$wrote" 2
kept clean-merged-plus
landed=

# closed unmerged, or no MR: what isn't on the server is kept
mr='state="closed"'
clean_case clean-closed-lost 1 "$lose" "" "$q_heads" 2
kept clean-closed-lost
says clean-closed-lost "commit not on origin/2-first-change nor origin/main"
clean_case clean-none-lost 1 "$lose" "$r_none" "$q_heads" 2
kept clean-none-lost
pushed=1
LOGHAS=('cleaned up: PR #1 closed unmerged')
clean_case clean-closed-pushed 0 "devflow: cleaned up: PR #1 closed unmerged" "$r_issue
$q_heads 200 $v/clean-closed-pushed.json" "$q_heads
$wrote" 2
gone clean-closed-pushed
git -C "$cbare" rev-parse --verify --quiet refs/heads/2-first-change >/dev/null || bad clean-closed-pushed "the remote branch was deleted"
clean_case clean-closed-remote-lost 1 "$lose" "" "$q_heads" 2 --remote
kept clean-closed-remote-lost
pushed=

# -- clean --prune --
r_closed_issue="GET $P/issues/2 200 $v/issue-closed.json"
prune_case() { # prune_case <case> <word> <reason> <routes beside the MR list> <requests after it> [flags...]
    local name=$1 word=$2 why=$3 routes=$4 reqs=$5 last='0 to remove, 1 kept'
    shift 5
    [[ " $* " != *" --yes "* ]] || last='0 removed, 1 kept'
    case $word in "would remove") last='1 to remove, 0 kept*' ;; removed) last='1 removed, 0 kept' ;; failed) last='0 to remove, 0 kept, 1 failed' ;; esac
    clean_case "$name" "$([ "$word" = failed ] && echo 1 || echo 0)" "$last" "$routes
${r_mrs:-$q_heads 200 $v/$name.json}" "$q_heads${reqs:+
$reqs}" --prune "$@"
    grep -qE "^$word  2-first-change  .*  $why\$" "$fx/$name/out" || bad "$name" "no '$word ... $why' line: $(cat "$fx/$name/out")"
}
landed=ff
mr='state="merged"'
at_tip=1
prune_case prune-merged "would remove" merged "" ""
kept prune-merged
prune_case prune-merged-yes removed merged "" "" --yes
gone prune-merged-yes
at_tip=
prune_case prune-reused keep "its issue is open and the branch is not the head of PR #1" "$r_issue" "$q_issue" --yes
kept prune-reused
prune_case prune-rebased removed merged "$r_closed_issue" "$q_issue" --yes
gone prune-rebased
prune_case prune-issue-404 keep "its issue can't be read as an issue and the branch is not the head of PR #1" "GET $P/issues/2 404 issue-404.json" "$q_issue" --yes
kept prune-issue-404
prune_case prune-issue-down failed "see the error above" "GET $P/issues/2 x -" "$q_issue"
kept prune-issue-down
landed=other
at_tip=1
prune_case prune-merged-lost keep "would lose work: commit not on origin/main: .*" "" "" --yes
kept prune-merged-lost
landed=
mr='state="opened"'
prune_case prune-open keep "open PR" "" "" --yes --abandoned
kept prune-open
mr='state="closed"'
prune_case prune-closed keep "PR closed unmerged: needs --abandoned" "" "" --yes
prune_case prune-closed-lost keep "would lose work: commit not on origin/2-first-change nor origin/main: .*" "" "" --yes --abandoned
kept prune-closed-lost
pushed=1
prune_case prune-closed-pushed removed "PR closed unmerged" "$r_issue" "$wrote" --yes --abandoned
gone prune-closed-pushed
at_tip=
mr='state="opened", source_project_id=1099' # the fork's open MR says nothing about this branch
prune_case prune-fork keep "no PR, and its issue is open" "$r_issue" "$q_issue" --yes --abandoned
kept prune-fork
r_mrs=$r_none
prune_case prune-none-closed removed "no PR, issue closed" "$r_closed_issue" "$q_issue
$q_user
$q_notes
$q_put" --yes --abandoned
gone prune-none-closed
r_mrs=
pushed=

exit "$fail"
