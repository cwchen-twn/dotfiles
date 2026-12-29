#!/usr/bin/env bash
# devflow clean: an issue's worktree and branch when its work ends without a merge. Part of
# `make test/devflow`.
#   scripts/check-devflow-clean.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# shellcheck source=scripts/devflow-tea-lib.sh
. "$(dirname "$0")/devflow-tea-lib.sh"

# ---- clean: an issue's worktree and branch when its work ends without a merge (#434) ----

# a closed, unmerged PR: removed, the remote branch stays, one log line; run from inside the worktree it removes
mk clean-closed
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
LOGHAS=('cleaned up: PR #335 closed unmerged')
RUN_IN=$repo/.claude/worktrees/$cb
t clean-closed 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
$q_c325" -- clean 325
gone clean-closed $cb
git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-closed "the remote branch was deleted without --remote"

# no PR at all (the list is empty)
mk clean-nopr
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-empty.json
$c325_comment"
LOGHAS=('cleaned up: no PR')
t clean-nopr 0 "devflow: cleaned up: no PR" "$q_plist
$q_c325" -- clean 325
gone clean-nopr $cb

# --remote deletes the remote branch too
mk clean-remote
mkbranch $cb
pushed $cb
server_merge ff $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
LOGHAS=('remote branch deleted')
t clean-remote 0 "devflow: cleaned up: PR #335 closed unmerged, remote branch deleted" "$q_plist
$q_p2
$q_c325" -- clean 325 --remote
gone clean-remote $cb
! git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-remote "the remote branch is still there"

# --remote deletes origin/<branch>: a commit only there is lost, so it is refused unless on the target (or --discard)
mk clean-remote-unmerged
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-remote-unmerged 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325 --remote
grep -qF "commit not on origin/main:" "$fx/clean-remote-unmerged/out" || bad clean-remote-unmerged "the output does not name the commit"
kept clean-remote-unmerged $cb
git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-remote-unmerged "the remote branch was deleted"
mk clean-remote-discard
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-remote-discard 0 "devflow: cleaned up: PR #335 closed unmerged (--discard), remote branch deleted" "$q_plist
$q_p2
$q_c325" -- clean 325 --remote --discard
gone clean-remote-discard $cb
! git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-remote-discard "the remote branch is still there"

# an ignored file would be deleted with the worktree: refused, and --discard removes it
mk clean-ignored
mkbranch $cb
pushed $cb
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$repo/.claude/worktrees/$cb/.env"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-ignored 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qF "ignored: .env" "$fx/clean-ignored/out" || bad clean-ignored "the output does not name the ignored file"
kept clean-ignored $cb
mk clean-ignored-discard
mkbranch $cb
pushed $cb
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$repo/.claude/worktrees/$cb/.env"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-ignored-discard 0 "devflow: cleaned up: PR #335 closed unmerged (--discard)" "$q_plist
$q_p2
$q_c325" -- clean 325 --discard
gone clean-ignored-discard $cb

# ignored files under regenerable dirs (build/, any __pycache__ or *_cache) are not work: removed without --discard
mk clean-ignored-build
mkbranch $cb
pushed $cb
printf 'build/\n__pycache__/\n.tool_cache/\n' >"$repo/.git/info/exclude"
mkdir -p "$repo/.claude/worktrees/$cb/build" "$repo/.claude/worktrees/$cb/src/__pycache__" "$repo/.claude/worktrees/$cb/.tool_cache"
echo x >"$repo/.claude/worktrees/$cb/build/audit.log"
echo x >"$repo/.claude/worktrees/$cb/src/__pycache__/m.pyc"
echo x >"$repo/.claude/worktrees/$cb/.tool_cache/c"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-ignored-build 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
$q_c325" -- clean 325
gone clean-ignored-build $cb

# a worktree on a detached HEAD, and a branch checked out in the main checkout: refused, --discard doesn't apply
mk clean-detached
mkbranch $cb
git -C "$repo/.claude/worktrees/$cb" checkout -q --detach
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-detached 1 "devflow: the worktree $repo/.claude/worktrees/$cb of $cb is on a detached HEAD (a rebase in progress?): finish or abort it by hand" "" -- clean 325 --discard
[ -e "$repo/.claude/worktrees/$cb" ] || bad clean-detached "the worktree was removed"
mk clean-maincheckout
git -C "$repo" checkout -q -b $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-maincheckout 1 "devflow: $cb is checked out in the main checkout: switch it to main first (--discard doesn't apply)" "" -- clean 325 --discard
git -C "$repo" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-maincheckout "the branch was removed"

# a merged PR whose worktree is outside .claude/worktrees: the real path is removed
mk clean-merged-elsewhere
git -C "$repo" worktree add -q --no-track -b 390-harness-log "$fx/$cur/elsewhere" origin/main
echo x >"$fx/$cur/elsewhere/change.txt"
git -C "$fx/$cur/elsewhere" add change.txt
git -C "$fx/$cur/elsewhere" commit -q -m "feat(x): a change"
git -C "$fx/$cur/elsewhere" push -q origin 390-harness-log:main
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-elsewhere 0 "$merged_sha" "$q_plist
$q_p2
$q_status_comment" -- clean 390
[ ! -e "$fx/$cur/elsewhere" ] || bad clean-merged-elsewhere "the worktree is still there"
! git -C "$repo" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad clean-merged-elsewhere "the branch is still there"

# --remote also checks the commits only the remote branch has (pushed from elsewhere): refused
mk clean-remote-extra
mkbranch $cb
pushed $cb
server_merge ff $cb
git clone -q -b $cb "$cbare" "$fx/$cur/other"
echo y >"$fx/$cur/other/remote-only.txt"
git -C "$fx/$cur/other" add remote-only.txt
git -C "$fx/$cur/other" commit -q -m "feat(x): only on the remote"
git -C "$fx/$cur/other" push -q origin $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-remote-extra 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325 --remote
grep -qF "commit not on origin/main: " "$fx/clean-remote-extra/out" || bad clean-remote-extra "the output does not name the commit"
grep -qF "only on the remote" "$fx/clean-remote-extra/out" || bad clean-remote-extra "the output lacks the remote-only commit"
kept clean-remote-extra $cb
git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad clean-remote-extra "the remote branch was deleted"

# an older PR still open on the branch: the newer closed one doesn't decide, and --list says the same
mk clean-oldopen
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-list-oldopen.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-oldopen 1 "devflow: PR #300 of $cb is still open: close it first" "$q_plist
$q_p2" -- clean 325
kept clean-oldopen $cb
mk clean-list-oldopen
mkbranch $cb
ROUTES="$r_plist pulls-list-oldopen.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-list-oldopen 0 "$cb  $repo/.claude/worktrees/$cb  PR #300 open" "$q_plist
$q_p2" -- clean --list

# a merged PR's branch checked out in the main checkout: refused before the merged path, no request
mk clean-merged-maincheckout
git -C "$repo" checkout -q -b 390-harness-log
ROUTES="$r_plist pulls-list-390.json"
t clean-merged-maincheckout 1 "devflow: 390-harness-log is checked out in the main checkout: switch it to main first (--discard doesn't apply)" "" -- clean 390
git -C "$repo" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad clean-merged-maincheckout "the branch was removed"

# a path with spaces: -z keeps it whole, so build/ still matches the regenerable list
mk clean-ignored-spaces
mkbranch $cb
pushed $cb
printf 'build/\n' >"$repo/.git/info/exclude"
mkdir "$repo/.claude/worktrees/$cb/build"
echo x >"$repo/.claude/worktrees/$cb/build/audit run.log"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-ignored-spaces 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
$q_c325" -- clean 325
gone clean-ignored-spaces $cb

# the PR's base branch is gone from origin (a stacked PR's parent): the target is the default branch, with a note
mk clean-nobase
mkbranch $cb
ROUTES="$r_plist pulls-list-nobase.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-nobase 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qF "devflow: origin/324-parent-branch does not exist: checking against origin/main" "$fx/clean-nobase/out" || bad clean-nobase "no note on the fallback"
grep -qF "commit not on origin/$cb nor origin/main:" "$fx/clean-nobase/out" || bad clean-nobase "the commit is not counted as lost"
kept clean-nobase $cb
mk clean-nobase-discard
mkbranch $cb
ROUTES="$r_plist pulls-list-nobase.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-nobase-discard 0 "devflow: cleaned up: PR #335 closed unmerged (--discard)" "$q_plist
$q_p2
$q_c325" -- clean 325 --discard
gone clean-nobase-discard $cb

# a base branch deleted on the server after the last fetch: clean fetches with --prune, so the fallback applies
mk clean-stalebase
mkbranch $cb
git clone -q "$cbare" "$fx/$cur/other"
git -C "$fx/$cur/other" push -q origin HEAD:refs/heads/324-parent-branch
git -C "$repo" fetch -q origin
git -C "$repo" rev-parse --verify -q refs/remotes/origin/324-parent-branch >/dev/null || bad clean-stalebase "the fixture has no stale ref"
git -C "$cbare" branch -q -D 324-parent-branch
ROUTES="$r_plist pulls-list-nobase.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-stalebase 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qF "devflow: origin/324-parent-branch does not exist: checking against origin/main" "$fx/clean-stalebase/out" || bad clean-stalebase "no note on the fallback"
kept clean-stalebase $cb

# regenerable names match at any depth, and a long refusal list is capped
mk clean-ignored-depth
mkbranch $cb
pushed $cb
printf 'ansible/.ansible/\nweb/node_modules/\n' >"$repo/.git/info/exclude"
mkdir -p "$repo/.claude/worktrees/$cb/ansible/.ansible" "$repo/.claude/worktrees/$cb/web/node_modules"
echo x >"$repo/.claude/worktrees/$cb/ansible/.ansible/x"
echo x >"$repo/.claude/worktrees/$cb/web/node_modules/x"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-ignored-depth 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
$q_c325" -- clean 325
gone clean-ignored-depth $cb
mk clean-ignored-many
mkbranch $cb
pushed $cb
printf '.env*\n' >"$repo/.git/info/exclude"
for i in $(seq 1 30); do echo x >"$repo/.claude/worktrees/$cb/.env$i"; done
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-ignored-many 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qxF "  ... and 10 more" "$fx/clean-ignored-many/out" || bad clean-ignored-many "no cap line"
[ "$(grep -c '^  ignored: ' "$fx/clean-ignored-many/out")" = 20 ] || bad clean-ignored-many "not 20 listed"
kept clean-ignored-many $cb

# a worktree dir deleted by hand is still registered: pruned, so the branch can go
mk clean-gone-worktree
mkbranch $cb
pushed $cb
rm -rf "$repo/.claude/worktrees/$cb"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-gone-worktree 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
$q_c325" -- clean 325
gone clean-gone-worktree $cb
mk clean-merged-gone-worktree
mkbranch 390-harness-log
server_merge ff 390-harness-log
rm -rf "$repo/.claude/worktrees/390-harness-log"
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-gone-worktree 0 "$merged_sha" "$q_plist
$q_p2
$q_status_comment" -- clean 390
merged_ok clean-merged-gone-worktree

# a merged PR: an ignored .env in the worktree is work too (refused, then --discard); the commits are on the base
mk clean-merged-ignored
mkbranch 390-harness-log
server_merge ff 390-harness-log
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$repo/.claude/worktrees/390-harness-log/.env"
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-ignored 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 390
grep -qF "ignored: .env" "$fx/clean-merged-ignored/out" || bad clean-merged-ignored "the output does not name the file"
merged_kept clean-merged-ignored
mk clean-merged-ignored-discard
mkbranch 390-harness-log
server_merge ff 390-harness-log
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$repo/.claude/worktrees/390-harness-log/.env"
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-ignored-discard 0 "$merged_sha" "$q_plist
$q_p2
$q_status_comment" -- clean 390 --discard
merged_ok clean-merged-ignored-discard

# a merged PR with --remote deletes the remote branch when the server left it, and logs it
mk clean-merged-remote
mkbranch 390-harness-log
git -C "$repo/.claude/worktrees/390-harness-log" push -q origin 390-harness-log
server_merge ff 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
LOGHAS=('merged as `'"$H"'`' 'remote branch deleted')
t clean-merged-remote 0 "$merged_sha" "$q_plist
$q_p2
$q_status_comment
$q_status_comment" -- clean 390 --remote
merged_ok clean-merged-remote
! git -C "$cbare" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad clean-merged-remote "the remote branch is still there"

# a merged PR whose remote branch got a commit after the merge: --remote refuses before anything is removed
mk clean-merged-remote-extra
mkbranch 390-harness-log
git -C "$repo/.claude/worktrees/390-harness-log" push -q origin 390-harness-log
server_merge ff 390-harness-log
git clone -q -b 390-harness-log "$cbare" "$fx/$cur/other"
echo y >"$fx/$cur/other/remote-only.txt"
git -C "$fx/$cur/other" add remote-only.txt
git -C "$fx/$cur/other" commit -q -m "feat(x): pushed after the merge"
git -C "$fx/$cur/other" push -q origin 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-merged-remote-extra 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 390 --remote
grep -qF "pushed after the merge" "$fx/clean-merged-remote-extra/out" || bad clean-merged-remote-extra "the output lacks the remote-only commit"
merged_kept clean-merged-remote-extra
git -C "$cbare" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad clean-merged-remote-extra "the remote branch was deleted"

# a short first page (a server that caps a page below 50) is not the last: the next page holds the PR
mk clean-shortpage
mkbranch $cb
pushed $cb
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-list.json
GET $o/pulls?state=all&limit=50&page=3 200 pulls-empty.json
$c325_comment"
t clean-shortpage 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_plist
$q_p2
GET $o/pulls?state=all&limit=50&page=3
$q_c325" -- clean 325
gone clean-shortpage $cb

# an untracked file: nothing is removed, no status line
mk clean-dirty
mkbranch $cb
pushed $cb
echo x >"$repo/.claude/worktrees/$cb/notes.txt"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-dirty 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qF "uncommitted or untracked: ?? notes.txt" "$fx/clean-dirty/out" || bad clean-dirty "the output does not name the file"
kept clean-dirty $cb

# a commit that is neither on the remote branch nor on the target: refused, then removed with --discard
mk clean-unpushed
mkbranch $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-unpushed 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_plist
$q_p2" -- clean 325
grep -qF "commit not on origin/$cb nor origin/main:" "$fx/clean-unpushed/out" || bad clean-unpushed "the output does not name the commit"
kept clean-unpushed $cb
mk clean-discard
mkbranch $cb
echo x >"$repo/.claude/worktrees/$cb/notes.txt"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
LOGHAS=('cleaned up: PR #335 closed unmerged (--discard)')
t clean-discard 0 "devflow: cleaned up: PR #335 closed unmerged (--discard)" "$q_plist
$q_p2
$q_c325" -- clean 325 --discard
gone clean-discard $cb

# a commit pushed and merged by rebase is on the target (git cherry), so it is not lost
mk clean-onmain
mkbranch $cb
server_merge rebase $cb
ROUTES="$r_plist pulls-empty.json
$c325_comment"
t clean-onmain 0 "devflow: cleaned up: no PR" "$q_plist
$q_c325" -- clean 325
gone clean-onmain $cb

# a merged PR takes post_merge's path: the sha first, the status line, the cleanup
mk clean-merged
mkbranch 390-harness-log
server_merge ff 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
LOGHAS=('merged as `'"$H"'`')
t clean-merged 0 "$merged_sha" "$q_plist
$q_p2
$q_status_comment" -- clean 390
merged_ok clean-merged

# an open PR, no branch, two branches, and a bad usage
mk clean-open
mkbranch 390-harness-log
ROUTES="$r_plist pulls-list-states.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-open 1 "devflow: PR #390 of 390-harness-log is still open: close it first" "$q_plist
$q_p2" -- clean 390
merged_kept clean-open
mk clean-nobranch
ROUTES=""
t clean-nobranch 1 "devflow: no branch or worktree of issue 777 in $repo" "" -- clean 777
mk clean-two
mkbranch 325-one
mkbranch 325-two
ROUTES=""
t clean-two 1 "devflow: issue 325 has 2 branches (325-one, 325-two): clean up by hand" "" -- clean 325
kept clean-two 325-one
kept clean-two 325-two
mk clean-noarg
t clean-noarg 2 "devflow: clean needs an issue number, --list or --prune" "" -- clean
mk clean-list-arg
t clean-list-arg 2 "devflow: clean --list takes no issue, --discard or --remote" "" -- clean --list 325

# --list: one line per issue branch with its worktree and the PR's state, and it only reads
mk clean-list
mkbranch $cb
mkbranch 390-harness-log
mkbranch 431-mermaid-zoom-cache
git -C "$repo" branch --no-track 999-no-pr origin/main
ROUTES="$r_plist pulls-list-states.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-list 0 "999-no-pr  -  no PR" "$q_plist
GET $o/pulls?state=all&limit=50&page=2" -- clean --list
for want in "$cb  $repo/.claude/worktrees/$cb  PR #335 closed unmerged" \
    "390-harness-log  $repo/.claude/worktrees/390-harness-log  PR #390 open" \
    "431-mermaid-zoom-cache  $repo/.claude/worktrees/431-mermaid-zoom-cache  PR #433 merged"; do
    grep -qxF "$want" "$fx/clean-list/out" || bad clean-list "the output lacks: $want"
done
! grep -v '^GET ' "$fx/clean-list/log" | grep -q . || bad clean-list "a request other than a GET was sent"
for b in $cb 390-harness-log 431-mermaid-zoom-cache; do kept clean-list "$b"; done
git -C "$repo" rev-parse --verify -q refs/heads/999-no-pr >/dev/null || bad clean-list "the branch was removed"

exit "$fail"
