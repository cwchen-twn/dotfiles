#!/usr/bin/env bash
# devflow merge and merge-asked: which PRs they take, what CI and Gitea must say first, and the one server
# rebase when the target moved. Part of `make test/devflow`.
#   scripts/check-devflow-merge.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# shellcheck source=scripts/devflow-tea-lib.sh
. "$(dirname "$0")/devflow-tea-lib.sh"

# ---- merge ----
mk merge-planned
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-planned.json pull-open-planned-ready.json
LOGHAS=('{"Do":"fast-forward-only","delete_branch_after_merge":true,"head_commit_id":"'"$H"'"}' 'merged as `'"$H"'`')
t merge-planned 0 "$merged_sha" "$q_merge_all" -- merge 390
merged_ok merge-planned

# div_routes <re-read before the merge call> <merge POST lines> [GET pulls/390 lines for the race re-read]: the PR as read
# before and after dropping WIP, then the merge call(s), then the PR as the merge left it.
div_routes() {
    ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/pulls/390 200 $1
${3:+$3
}GET $o/pulls/390 200 pull-390-merged.json
$r_status
PATCH $o/pulls/390 201 pull-open-planned-ready.json
$2
$r_status_comment"
}
q_start="$q_planned
$q_status
PATCH $o/pulls/390
$q_pull"
did_not_ff() { # did_not_ff <case>: no fast-forward request was sent
    ! grep -qF '"Do":"fast-forward-only"' "$fx/$1/log" || bad "$1" "a fast-forward request was sent"
}
ff_body='{"Do":"fast-forward-only","delete_branch_after_merge":true,"head_commit_id":"'"$H"'"}'
rb_body='{"Do":"rebase","delete_branch_after_merge":true,"head_commit_id":"'"$H"'"}'
post_ok="POST $o/pulls/390/merge 200 merge-200.txt"
post_500="POST $o/pulls/390/merge 500 err-500-merge.json"
post_405="POST $o/pulls/390/merge 405 err-405-merge.json"
post_409="POST $o/pulls/390/merge 409 err-409-content-version.json"
# the 500's message spans several lines: the last one is git's, and the first starts with the request
err_500="fatal: Not possible to fast-forward, aborting."
had_500() { # had_500 <case>: the output has the original 500 error
    grep -qF "devflow: POST $o/pulls/390/merge: HTTP 500: Merge DivergingFastForwardOnly Error: exit status 128 - hint: Diverging" \
        "$fx/$1/out" || bad "$1" "the output lacks the original 500 error"
}
err_405="devflow: POST $o/pulls/390/merge: HTTP 405: stand-in: the target branch has moved"

# the PR reads diverged before the call: one rebase request, never a fast-forward one
mk merge-diverged
mkbranch 390-harness-log
server_merge rebase 390-harness-log
div_routes pull-open-planned-diverged.json "$post_ok"
LOGHAS=("$rb_body" 'merged as `'"$H"'`')
t merge-diverged 0 "$merged_sha" "$q_start
$q_merge
$q_pull
$q_status_comment" -- merge 390
did_not_ff merge-diverged
merged_ok merge-diverged

# merge-asked shares cmd_merge
mk merge-asked-diverged
mkbranch 390-harness-log
server_merge rebase 390-harness-log
div_routes pull-open-planned-diverged.json "$post_ok"
LOGHAS=("$rb_body")
t merge-asked-diverged 0 "$merged_sha" "$q_pull
$q_status
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge-asked 390
did_not_ff merge-asked-diverged
merged_ok merge-asked-diverged

# a diverged PR whose rebase fails: reported, not retried, nothing removed
mk merge-diverged-rebase-fails
mkbranch 390-harness-log
div_routes pull-open-planned-diverged.json "$post_405"
LOGHAS=("$rb_body")
t merge-diverged-rebase-fails 1 "$err_405" "$q_start
$q_merge" -- merge 390
did_not_ff merge-diverged-rebase-fails
merged_kept merge-diverged-rebase-fails

# the race: the PR read as not diverged, the fast-forward failed with any HTTP status, the target had moved by the
# re-read, so one rebase request. The 500 is Gitea 1.27.0's answer for a diverged branch (message as printed).
for pair in "500:$post_500" "405:$post_405" "409:$post_409"; do
    code=${pair%%:*}
    mk "merge-race-$code"
    mkbranch 390-harness-log
    server_merge rebase 390-harness-log
    div_routes pull-open-planned-ready.json "${pair#*:}
$post_ok" "GET $o/pulls/390 200 pull-open-planned-diverged.json"
    LOGHAS=("$ff_body" "$rb_body" 'merged as `'"$H"'`')
    t "merge-race-$code" 0 "$merged_sha" "$q_start
$q_merge
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge 390
    merged_ok "merge-race-$code"
done

# the fast-forward failed but the PR has not diverged on the re-read: the original error, no second merge request
for code in 500 405; do
    mk "merge-fail-$code-no-race"
    mkbranch 390-harness-log
    post_n=post_$code
    err_n=err_$code
    div_routes pull-open-planned-ready.json "${!post_n}
$post_ok"
    LOGHAS=("$ff_body")
    t "merge-fail-$code-no-race" 1 "${!err_n}" "$q_start
$q_merge
$q_pull" -- merge 390
    [ "$code" != 500 ] || had_500 "merge-fail-$code-no-race"
    merged_kept "merge-fail-$code-no-race"
done

# the re-read after the failure says something else: the original error, no second merge request
race_case() { # race_case <case> <re-read fixture> [GET status]
    mk "$1"
    mkbranch 390-harness-log
    div_routes pull-open-planned-ready.json "$post_500
$post_ok" "GET $o/pulls/390 ${3:-200} $2"
    LOGHAS=("$ff_body")
    t "$1" 1 "$err_500" "$q_start
$q_merge
$q_pull" -- merge 390
    had_500 "$1"
    merged_kept "$1"
}
race_case merge-race-head-moved pull-open-planned-moved-diverged.json
race_case merge-race-merged pull-390-merged.json
# the fast-forward landed though the call failed: the target's tip is the PR's own head, not somebody else's commit
race_case merge-race-landed pull-open-planned-landed.json
race_case merge-race-closed pull-closed-unmerged.json
race_case merge-race-reread-fails err-404.json 404
race_case merge-race-no-merge-base pull-open-planned-nomergebase.json
race_case merge-race-bad-base pull-open-planned-badbase.json

# a failed rebase after a race is not retried
mk merge-race-rebase-fails
mkbranch 390-harness-log
div_routes pull-open-planned-ready.json "$post_500
$post_405
$post_ok" "GET $o/pulls/390 200 pull-open-planned-diverged.json"
LOGHAS=("$ff_body" "$rb_body")
t merge-race-rebase-fails 1 "$err_405" "$q_start
$q_merge
$q_pull
$q_merge" -- merge 390
merged_kept merge-race-rebase-fails

# merge_base or base.sha missing or not a sha: no merge request
for kind in nomergebase badbase nummergebase; do
    mk "merge-$kind"
    mkbranch 390-harness-log
    div_routes "pull-open-planned-$kind.json" "$post_ok"
    t "merge-$kind" 1 "devflow: PR 390: merge_base or base.sha is missing or not a commit sha*" "$q_start" -- merge 390
    merged_kept "merge-$kind"
done

# a merge-back PR is never rebased: refused before any merge request when it reads diverged ...
mk merge-back
printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: release\n```\n' >"$repo/CLAUDE.md"
mkbranch 390-harness-log
ROUTES="GET $o/pulls/390 200 pull-open-mergeback.json
GET $o/pulls/390 200 pull-open-mergeback-diverged.json
$r_status
$post_ok"
t merge-back 1 "*a merge-back PR is never rebased on the server*" "$q_pull
$q_status
$q_pull" -- merge-asked 390
merged_kept merge-back

# ... under the branch names multi-branch.md gives it too, where the head is not the maintenance branch itself ...
for kind in issue issue-2; do
    mk "merge-back-$kind"
    printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: release\n```\n' >"$repo/CLAUDE.md"
    mkbranch 390-harness-log
    ROUTES="GET $o/pulls/390 200 pull-open-mergeback-$kind-diverged.json
$r_status
$post_ok"
    t "merge-back-$kind" 1 "*a merge-back PR is never rebased on the server*" "$q_pull
$q_status
$q_pull" -- merge-asked 390
    merged_kept "merge-back-$kind"
done

# ... and when the target moved in the race: the original error plus the explanation, no rebase request
mk merge-back-race
printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: release\n```\n' >"$repo/CLAUDE.md"
mkbranch 390-harness-log
ROUTES="GET $o/pulls/390 200 pull-open-mergeback.json
GET $o/pulls/390 200 pull-open-mergeback.json
GET $o/pulls/390 200 pull-open-mergeback-diverged.json
$r_status
$post_500
$post_ok"
LOGHAS=('"Do":"fast-forward-only","delete_branch_after_merge":false')
t merge-back-race 1 "$err_500 -- a merge-back PR is never rebased on the server*" "$q_pull
$q_status
$q_pull
$q_merge
$q_pull" -- merge-asked 390
had_500 merge-back-race
did_not_rebase=$(grep -c '"Do":"rebase"' "$fx/merge-back-race/log" || true)
[ "$did_not_rebase" = 0 ] || bad merge-back-race "a rebase request was sent"
merged_kept merge-back-race

mk merge-no-class
ROUTES="GET $o/pulls/390 200 pull-open-plain.json
$f1 200 pull-files-code.json"
t merge-no-class 1 "devflow: PR 390 is in no class (planned, docs, deps-minor): run \`devflow merge-asked 390\` if the user agrees" "$q_pull
$f1" -- merge 390

mk merge-docs
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-plain.json pull-open-plain-ready.json "$f1 200 pull-files-docs.json"
t merge-docs 0 "$merged_sha" "$q_pull
$f1
$q_status
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge 390
merged_ok merge-docs

mk merge-docs-agents
ROUTES="GET $o/pulls/390 200 pull-open-plain.json
$f1 200 pull-files-agents.json"
t merge-docs-agents 1 "devflow: PR 390 is in no class*" "$q_pull
$f1" -- merge 390

mk merge-asked
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-plain.json pull-open-plain-ready.json
t merge-asked 0 "$merged_sha" "$q_merge_asked" -- merge-asked 390
merged_ok merge-asked
# the real Renovate PR (renovate-config #27, routed under this repo's path), a minor update in its table
r27="GET $o/commits/cba813c074ba435e14bacb479cf6dffeec75b235/status 200 status-renovate-27.json"
q27="GET $o/pulls/27"
q27s="GET $o/commits/cba813c074ba435e14bacb479cf6dffeec75b235/status"
mk merge-deps-minor
ROUTES="GET $o/pulls/27 200 pull-renovate-27-open.json
GET $o/pulls/27 200 pull-renovate-27-open.json
GET $o/pulls/27 200 pull-renovate-27.json
$r27
POST $o/pulls/27/merge 200 merge-200.txt"
LOGHAS=('"delete_branch_after_merge":true')
t merge-deps-minor 0 "89bf4dc63ce81eff4d6da0569be08943ecd322e1" "$q27
$q27s
$q27
POST $o/pulls/27/merge
$q27" -- merge 27

mk merge-rerun-renovate
ROUTES="GET $o/pulls/27 200 pull-renovate-27.json"
t merge-rerun-renovate 0 "89bf4dc63ce81eff4d6da0569be08943ecd322e1" "$q27" -- merge 27

for kind in major digest mixed notable; do
    mk "merge-deps-$kind"
    ROUTES="GET $o/pulls/27 200 pull-renovate-27-$kind.json
GET $o/pulls/27/files?limit=50&page=1 200 pull-files-code.json"
    t "merge-deps-$kind" 1 "devflow: PR 27 is in no class*" "$q27
GET $o/pulls/27/files?limit=50&page=1" -- merge 27
done

mk merge-ci-failure
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-failure.json"
t merge-ci-failure 1 "devflow: PR 390: CI is failure on $H" "$q_planned
$q_status" -- merge 390

mk merge-head-moved
other=0123456789abcdef0123456789abcdef01234567
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned-moved.json
GET $o/commits/$other/status 200 status-395.json"
t merge-head-moved 1 "devflow: CI's status is for $H, not the head $other" "$q_planned
GET $o/commits/$other/status" -- merge 390

mk merge-no-ci
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-planned.json pull-open-planned-ready.json "GET $o/actions/runs?head_sha=$H 200 runs-empty.json"
ROUTES=${ROUTES/$r_status/GET $o/commits/$H/status 200 status-nostatuses.json}
t merge-no-ci 0 "$merged_sha" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge 390
merged_ok merge-no-ci

mk merge-ci-unfinished
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-407-pending.json"
t merge-ci-unfinished 1 "devflow: PR 390: CI has not finished on $H" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H" -- merge 390

mk merge-not-mergeable
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/pulls/390 200 pull-open-planned-notmergeable.json
$r_status
PATCH $o/pulls/390 201 pull-open-planned-notmergeable.json"
t merge-not-mergeable 1 "devflow: PR 390 is not mergeable*" "$q_planned
$q_status
PATCH $o/pulls/390
$q_pull" -- merge 390

mk merge-cherry-plus
mkbranch 390-harness-log
server_merge other 390-harness-log
merge_routes pull-open-planned.json pull-open-planned-ready.json
t merge-cherry-plus 1 "devflow: merged as $H, but git cherry shows 1 patch(es) of 390-harness-log not on origin/main (+ *): nothing was removed" "$q_merge_all" -- merge 390
merged_kept merge-cherry-plus

mk merge-closed
ROUTES="GET $o/pulls/390 200 pull-closed-unmerged.json"
t merge-closed 1 "devflow: PR 390 is closed, not open" "$q_pull" -- merge 390

mk merge-404
ROUTES="GET $o/pulls/390 404 err-404.json"
t merge-404 1 "devflow: GET $o/pulls/390: HTTP 404: not found" "$q_pull" -- merge 390

mk merge-bad-label
ROUTES="GET $o/pulls/390 200 pull-open-badlabel.json"
t merge-bad-label 1 "devflow: PR 390: the head label '390-x;id' fails the allowlist" "$q_pull" -- merge 390

# the PR's marker is its own claim: the linked issue's plan has to say Merge: agent too
mk merge-planned-issue-ask
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/issues/390 200 issue-390-merge-ask.json
$f1 200 pull-files-code.json"
t merge-planned-issue-ask 1 "devflow: PR 390 is in no class (planned, docs, deps-minor): run \`devflow merge-asked 390\` if the user agrees" "$q_planned
$f1" -- merge 390

# docs: the agents' own files, renames and non-Markdown files are not docs
for kind in claudemd agentsmd rtkmd rename docs-png privateclaude exactskills claudelocal nestedreadme; do
    mk "merge-docs-$kind"
    pr=pull-open-plain.json
    [ "$kind" = rename ] && pr=pull-open-plain-1.json
    ROUTES="GET $o/pulls/390 200 $pr
$f1 200 pull-files-$kind.json"
    t "merge-docs-$kind" 1 "devflow: PR 390 is in no class*" "$q_pull
$f1" -- merge 390
done

mk merge-docs-real-files
ROUTES="GET $o/pulls/390 200 pull-open-plain-22.json
$f1 200 pull-files-395.json"
t merge-docs-real-files 1 "devflow: PR 390 is in no class*" "$q_pull
$f1" -- merge 390

mk merge-docs-count
ROUTES="GET $o/pulls/390 200 pull-open-plain-5.json
$f1 200 pull-files-docs.json"
t merge-docs-count 1 "devflow: PR 390: 2 files listed, but the PR has 5 changed files" "$q_pull
$f1" -- merge 390

mk merge-docs-pages
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-plain-53.json pull-open-plain-53-ready.json "$f1 200 pull-files-page1.json
GET $o/pulls/390/files?limit=50&page=2 200 pull-files-page2.json"
t merge-docs-pages 0 "$merged_sha" "$q_pull
$f1
GET $o/pulls/390/files?limit=50&page=2
$q_status
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge 390
merged_ok merge-docs-pages

# a merge-back PR keeps its head branch, and nothing is cleaned up locally
mk merge-back-ok
printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: release\n```\n' >"$repo/CLAUDE.md"
mkbranch 390-harness-log
ROUTES="GET $o/pulls/390 200 pull-open-mergeback.json
GET $o/pulls/390 200 pull-open-mergeback.json
GET $o/pulls/390 200 pull-mergeback-merged.json
$r_status
POST $o/pulls/390/merge 200 merge-200.txt"
LOGHAS=('"delete_branch_after_merge":false')
t merge-back-ok 0 "$merged_sha" "$q_pull
$q_status
$q_pull
$q_merge
$q_pull" -- merge-asked 390
merged_kept merge-back-ok

# a rerun on a PR the server already merged: the status line and the cleanup, once
mk merge-rerun
mkbranch 390-harness-log
server_merge ff 390-harness-log
ROUTES="GET $o/pulls/390 200 pull-390-merged.json
$r_status_comment"
LOGHAS=('merged as `'"$H"'`')
t merge-rerun 0 "$merged_sha" "$q_pull
$q_status_comment" -- merge 390
merged_ok merge-rerun
mk merge-rerun-again
ROUTES="GET $o/pulls/390 200 pull-390-merged.json
GET user 200 user.json
GET $o/issues/390/comments 200 comments-flow-merged.json"
t merge-rerun-again 0 "$merged_sha" "$q_pull
GET user
GET $o/issues/390/comments" -- merge 390

# after the merge the sha is printed first, and a failed step is reported with exit 1 (the merge isn't hidden)
mk merge-status-fails
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-planned.json pull-open-planned-ready.json
ROUTES=${ROUTES/PATCH $o\/issues\/comments\/8069 200 patch-comment-200.json/PATCH $o\/issues\/comments\/8069 404 err-404.json}
t merge-status-fails 1 "devflow: PATCH $o/issues/comments/8069: HTTP 404: not found" "$q_merge_all" -- merge 390
merged_ok merge-status-fails
grep -q "^$H\$" "$fx/merge-status-fails/out" || bad merge-status-fails "the merged sha was not printed first"

mk merge-status-404
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 404 status-nostatus-404.json"
t merge-status-404 1 "devflow: GET $o/commits/$H/status: HTTP 404: object does not exist*" "$q_planned
$q_status" -- merge 390

mk merge-status-warning
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-warning.json"
t merge-status-warning 1 "devflow: PR 390: CI is failure on $H" "$q_planned
$q_status" -- merge 390

mk merge-no-status-context
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-395.json"
t merge-no-status-context 1 "devflow: PR 390: no (pull_request) status on $H, though its 2 run(s) succeeded: run \`devflow merge-asked 390\` if the user agrees" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H" -- merge 390

# the PR's issue is its branch's number: a body that closes another issue changes nothing
mk merge-branch-issue
ROUTES="GET $o/pulls/390 200 pull-open-planned-lbl388.json
GET $o/issues/388 200 issue-388.json
GET $o/issues/390 200 issue-390-merge-agent.json
$f1 200 pull-files-code.json"
t merge-branch-issue 1 "devflow: PR 390 is in no class*" "$q_pull
GET $o/issues/388
$f1" -- merge 390

# a planned PR whose body says Fixes (not Closes) is still planned: the issue comes from the branch
mk merge-planned-fixes
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-planned-fixes.json pull-open-planned-fixes-ready.json
t merge-planned-fixes 0 "$merged_sha" "$q_merge_all" -- merge 390
merged_ok merge-planned-fixes

# issues/<n> also serves PRs: that is no issue
mk merge-issue-is-pr
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/issues/390 200 issue-390-is-pr.json"
t merge-issue-is-pr 1 "devflow: issue 390 is a pull request, not an issue" "$q_planned" -- merge 390

# a Renovate PR has no issue, whatever its release notes say: no request touches issues/12
mk merge-renovate-fixes
ROUTES="GET $o/pulls/27 200 pull-renovate-27-fixes-open.json
GET $o/pulls/27 200 pull-renovate-27-fixes-open.json
GET $o/pulls/27 200 pull-renovate-27-fixes.json
$r27
POST $o/pulls/27/merge 200 merge-200.txt"
t merge-renovate-fixes 0 "89bf4dc63ce81eff4d6da0569be08943ecd322e1" "$q27
$q27s
$q27
POST $o/pulls/27/merge
$q27" -- merge 27
grep -q 'issues/12' "$fx/merge-renovate-fixes/log" && bad merge-renovate-fixes "a request touched issues/12"

# a table in the release notes is no Update table
mk merge-deps-notes-table
ROUTES="GET $o/pulls/27 200 pull-renovate-27-notes-table.json
GET $o/pulls/27/files?limit=50&page=1 200 pull-files-code.json"
t merge-deps-notes-table 1 "devflow: PR 27 is in no class*" "$q27
GET $o/pulls/27/files?limit=50&page=1" -- merge 27

# runs of any event count: push-only runs that succeeded still leave no (pull_request) status, running ones wait and
# failed ones fail
mk merge-push-ok
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-only.json"
t merge-push-ok 1 "devflow: PR 390: no (pull_request) status on $H, though its 1 run(s) succeeded: run \`devflow merge-asked 390\` if the user agrees" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H" -- merge 390

mk merge-push-ok-asked
mkbranch 390-harness-log
server_merge ff 390-harness-log
merge_routes pull-open-plain.json pull-open-plain-ready.json "GET $o/actions/runs?head_sha=$H 200 runs-push-only.json"
ROUTES=${ROUTES/$r_status/GET $o/commits/$H/status 200 status-nostatuses.json}
t merge-push-ok-asked 0 "$merged_sha" "$q_pull
$q_status
GET $o/actions/runs?head_sha=$H
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment" -- merge-asked 390
grep -qF "devflow: no (pull_request) status; all 1 run(s) succeeded; merging as the user asked" "$fx/merge-push-ok-asked/out" || bad merge-push-ok-asked "the stderr note is missing"
merged_ok merge-push-ok-asked

# no option widens `devflow merge`, whatever its spelling (-'-asked' reaches argparse as --asked), and a subcommand name
# is matched whole: the allow rule `devflow merge *` can only ever reach plain merge
n=0
for flag in --asked --asked=1 --ask --as --a -'-asked'; do
    n=$((n + 1))
    mk "merge-flag$n"
    ROUTES=""
    t "merge-flag$n" 2 "*unrecognized arguments: *" "" -- merge 390 "$flag"
done
for sub in merge-a merge-ask mer m merge_asked MERGE-ASKED; do
    n=$((n + 1))
    mk "merge-sub$n"
    ROUTES=""
    t "merge-sub$n" 2 "*invalid choice*" "" -- "$sub" 390
done

mk merge-push-running
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-running.json"
t merge-push-running 1 "devflow: PR 390: CI has not finished on $H" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H" -- merge 390

mk merge-push-failed
ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-failed.json"
t merge-push-failed 1 "devflow: PR 390: CI is failure on $H: a run did not succeed" "$q_planned
$q_status
GET $o/actions/runs?head_sha=$H" -- merge 390

mk merge-docs-rules
ROUTES="GET $o/pulls/390 200 pull-open-plain-3.json
$f1 200 pull-files-docsrules.json"
t merge-docs-rules 1 "devflow: PR 390 is in no class*" "$q_pull
$f1" -- merge 390

exit "$fail"
