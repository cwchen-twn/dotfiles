#!/usr/bin/env bash
# devflow (home/dot_local/bin/executable_devflow) against a fake `tea` and a real git fixture. The fake tea
# (scripts/fixtures/devflow/fake-tea) answers from fixture files copied from real captures (README there), logs every
# request, and fails loud on one it has no route for. The git fixture is a bare origin plus clones under
# build/devflow-fixture, whose origin URL is a Gitea one rewritten to the bare repo (insteadOf), so `start` runs git for
# real. Every case asserts the exit status, the last output line and the requests logged: a case that prints
# nothing fails.
#   scripts/check-devflow.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org

script=${1:-home/dot_local/bin/executable_devflow}
[ -x "$script" ] || {
    echo "check-devflow: $script is not an executable file" >&2
    exit 1
}
script=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")
fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/devflow
[ -x "$fxdir/fake-tea" ] || {
    echo "check-devflow: $fxdir/fake-tea is not an executable file" >&2
    exit 1
}

fx=$PWD/build/devflow-fixture
rm -rf "$fx"
mkdir -p "$fx/bin"
ln -s "$fxdir/fake-tea" "$fx/bin/tea"
# mise trusts by path in the user's state: a shim that logs the call keeps the fixture away from it.
printf '#!/bin/sh\necho "$PWD $*" >>"%s/mise.log"\n' "$fx" >"$fx/bin/mise"
chmod +x "$fx/bin/mise"

url=https://git.example.org/cwchen-twn/dotfiles.git
bare=$fx/origin.git
git init -q --bare -b main "$bare"
git init -q -b main "$fx/seed"
printf '# fixture\n\n## Git profile\n\n```text\ndefault-branch: main   # the target\nmaintenance-branch: none\n```\n' >"$fx/seed/CLAUDE.md"
printf '[tools]\n' >"$fx/seed/mise.toml"
git -C "$fx/seed" add -A
git -C "$fx/seed" commit -q -m seed
git -C "$fx/seed" push -q "$bare" main

repo=
cur=
cbare=
mk() { # mk <case> [origin url]: a clone whose origin URL is the forge's and whose fetches go to the case's bare copy
    cur=$1
    repo=$fx/$1/dotfiles
    cbare=$fx/$1/origin.git
    mkdir -p "$fx/$1"
    cp -r "$bare" "$cbare"
    git clone -q "$cbare" "$repo"
    git -C "$repo" remote set-url origin "${2:-$url}"
    git -C "$repo" config "url.$cbare.insteadOf" "${2:-$url}"
    : >"$fx/$1/log"
}
mkbranch() { # mkbranch <branch> [0 for no commit]: a worktree of the case's clone with one commit on it
    local w=$repo/.claude/worktrees/$1
    git -C "$repo" worktree add -q --no-track -b "$1" "$w" origin/main
    if [ "${2:-1}" = 1 ]; then
        echo "$1" >"$w/change.txt"
        git -C "$w" add change.txt
        git -C "$w" commit -q -m "feat(x): a change"
    fi
}
server_merge() { # server_merge ff|rebase|other <branch>: what Gitea does to the case's origin when it merges
    if [ "$1" = ff ]; then
        git -C "$repo" push -q origin "$2:main"
        return
    fi
    local srv=$fx/$cur/srv
    git clone -q "$cbare" "$srv"
    echo other >"$srv/other.txt"
    git -C "$srv" add other.txt
    git -C "$srv" commit -q -m "other: a change from somewhere else"
    if [ "$1" = rebase ]; then # the branch's patch lands with a new hash
        git -C "$srv" fetch -q "$repo" "$2"
        git -C "$srv" cherry-pick FETCH_HEAD >/dev/null
    fi
    git -C "$srv" push -q origin HEAD:main
}

fail=0
bad() {
    echo "FAIL $1: $2" >&2
    fail=1
}

# t <name> <want status> <want last line, a glob> <want requests, one "METHOD endpoint" per line> -- <devflow args>
# Routes come from the ROUTES variable; LOGHAS lists fragments each request log must hold.
LOGHAS=()
EXTRA_ENV=()
RUN_IN=
WANT_PREV=
EXACT=
STDIN=
t() {
    local name=$1 want=$2 last=$3 reqs=$4 out rc=0 got
    shift 5
    printf '%s\n' "${ROUTES:-}" >"$fx/$name/routes"
    out=$(cd "${RUN_IN:-$repo}" && env PATH="$fx/bin:$PATH" FAKE_TEA_ROUTES="$fx/$name/routes" FAKE_TEA_LOG="$fx/$name/log" \
        DEVFLOW_TODAY=2026-12-15 ${EXTRA_ENV[@]+"${EXTRA_ENV[@]}"} python3 -I "$script" "$@" 2>&1 <"${STDIN:-/dev/null}") || rc=$?
    printf '%s\n' "$out" >"$fx/$name/out"
    got=$(cut -d' ' -f1,2 "$fx/$name/log")
    if [ "$rc" != "$want" ]; then
        bad "$name" "exit $rc, expected $want: $out"
    elif [ -z "$out" ]; then
        bad "$name" "no output"
    elif [[ $(printf '%s\n' "$out" | tail -n 1) != $last && $(printf '%s\n' "$out" | tail -n 1) != "$last" ]]; then
        bad "$name" "last line '$(printf '%s\n' "$out" | tail -n 1)' does not match '$last'"
    elif [ -n "$WANT_PREV" ] && [[ $(printf '%s\n' "$out" | tail -n 2 | head -n 1) != "$WANT_PREV" ]]; then
        bad "$name" "the line before the last is '$(printf '%s\n' "$out" | tail -n 2 | head -n 1)', expected '$WANT_PREV'"
    elif [ "$got" != "$reqs" ]; then
        bad "$name" "requests were:
$got
expected:
$reqs"
    else
        local i ok=1
        for ((i = 0; i < ${#LOGHAS[@]}; i++)); do
            grep -qF -- "${LOGHAS[i]}" "$fx/$name/log" || {
                bad "$name" "the request log lacks: ${LOGHAS[i]}"
                ok=0
            }
        done
        if [ -n "$EXACT" ] && [ "$(cat "$fx/$name/log")" != "$EXACT" ]; then
            bad "$name" "the request log is not exactly the expected one:
$(cat "$fx/$name/log")
expected:
$EXACT"
            ok=0
        fi
        [ "$ok" = 1 ] && echo "ok   $name"
    fi
    EXACT=
    STDIN=
    LOGHAS=()
    EXTRA_ENV=()
    RUN_IN=
    WANT_PREV=
}

o=repos/cwchen-twn/dotfiles
r_issue="GET $o/issues/388 200 issue-388.json"
r_user="GET user 200 user.json"
r_comments="GET $o/issues/388/comments 200 comments-empty.json"
r_post="POST $o/issues/388/comments 201 post-comment-201.json"
q_issue="GET $o/issues/388"
q_comments="GET $o/issues/388/comments"
q_post="POST $o/issues/388/comments"
url201=https://git.chenantunez.com/cwchen-twn/dotfiles/issues/388#issuecomment-8174

# ---- start ----
mk start-ok
ROUTES="$r_issue
$r_user
$r_comments
$r_post"
LOGHAS=("worktree created at \`$repo/.claude/worktrees/388-paved-road\`" '<!-- flow:status -->' '- [ ] A design note for')
t start-ok 0 "$repo/.claude/worktrees/388-paved-road" "$q_issue
GET user
$q_comments
$q_post" -- start 388 paved-road
wt=$repo/.claude/worktrees/388-paved-road
[ "$(git -C "$wt" rev-parse --abbrev-ref HEAD)" = 388-paved-road ] || bad start-ok "the worktree is not on 388-paved-road"
[ -z "$(git -C "$repo" config --get branch.388-paved-road.remote || true)" ] || bad start-ok "the branch tracks a remote"
[ "$(git -C "$wt" rev-parse HEAD)" = "$(git -C "$bare" rev-parse main)" ] || bad start-ok "the branch is not at origin/main"
[ "$(cat "$fx/mise.log")" = "$wt trust" ] || bad start-ok "mise trust did not run in the worktree: $(cat "$fx/mise.log")"

mk start-board
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 201 patch-issue-201.json
$r_user
$r_comments
$r_post"
LOGHAS=('{"content_version":1,"projects":[2]}')
t start-board 0 "$repo/.claude/worktrees/388-paved-road" "$q_issue
PATCH $o/issues/388
GET user
$q_comments
$q_post" -- start 388 paved-road

mk start-existing-comment
ROUTES="$r_issue
$r_user
GET $o/issues/388/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 200 patch-comment-200.json"
LOGHAS=('worktree created at')
t start-existing-comment 0 "$repo/.claude/worktrees/388-paved-road" "$q_issue
GET user
$q_comments
PATCH $o/issues/comments/8069" -- start 388 paved-road

mk start-closed
ROUTES="GET $o/issues/388 200 issue-388-closed.json"
t start-closed 1 "devflow: issue 388 is closed, not open" "$q_issue" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-closed "a worktree was created"

mk start-404
ROUTES="GET $o/issues/388 404 err-404.json"
t start-404 1 "devflow: GET $o/issues/388: HTTP 404: not found" "$q_issue" -- start 388 paved-road

mk start-409
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 409 err-409-content-version.json"
t start-409 1 "devflow: PATCH $o/issues/388: HTTP 409: the issue is already changed" "$q_issue
PATCH $o/issues/388
$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-409 "a worktree was created"

mk start-no-status
ROUTES="GET $o/issues/388 - issue-388.json"
t start-no-status 1 "devflow: GET $o/issues/388: no HTTP status line from tea -i*" "$q_issue" -- start 388 paved-road

mk start-unmapped
ROUTES=""
t start-unmapped 1 "*fake-tea: no fixture for GET $o/issues/388*" "$q_issue" -- start 388 paved-road

mk start-bad-slug
ROUTES=""
t start-bad-slug 2 "devflow: slug 'Bad_Slug' fails the allowlist \[a-z0-9-\]" "" -- start 388 Bad_Slug

mk start-other-branch
mkdir -p "$repo/.claude/worktrees/388-paved-road"
ROUTES="$r_issue"
t start-other-branch 1 "devflow: $repo/.claude/worktrees/388-paved-road exists but is not a worktree on branch 388-paved-road (it is on main)" "$q_issue" -- start 388 paved-road

mk start-resume
git -C "$repo" worktree add -q --no-track -b 388-paved-road "$repo/.claude/worktrees/388-paved-road" origin/main
: >"$fx/mise.log"
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 201 patch-issue-201.json
$r_user
GET $o/issues/388/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 200 patch-comment-200.json"
LOGHAS=('worktree resumed at')
t start-resume 0 "$repo/.claude/worktrees/388-paved-road" "$q_issue
PATCH $o/issues/388
GET user
$q_comments
PATCH $o/issues/comments/8069" -- start 388 paved-road
[ "$(cat "$fx/mise.log")" = "$repo/.claude/worktrees/388-paved-road trust" ] || bad start-resume "mise trust did not run: $(cat "$fx/mise.log")"
[ "$(git -C "$repo" worktree list | wc -l)" = 2 ] || bad start-resume "a second worktree appeared"

mk start-board-200
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 200 patch-issue-201.json"
t start-board-200 1 "devflow: PATCH $o/issues/388: HTTP 200" "$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-board-200 "a worktree was created"

mk start-board-missing
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 201 patch-issue-201-noboard.json"
t start-board-missing 1 "devflow: issue 388: the board PATCH answered without project 2" "$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-board-missing "a worktree was created"

mk start-github https://github.com/someone/proj.git
t start-github 2 "devflow: github.com is not Gitea: use forges.md" "" -- start 388 paved-road
mk status-gitlab git@gitlab.example.com:acme/sub.git
t status-gitlab 2 "devflow: gitlab.example.com is not Gitea: use forges.md" "" -- status 388 "done"
mk start-selfhosted-gitlab https://gitlab.corp.example.org/acme/proj.git
t start-selfhosted-gitlab 2 "devflow: gitlab.corp.example.org is not Gitea: use forges.md" "" -- start 388 paved-road

# ---- status ----
mk status-update
ROUTES="$r_user
GET $o/issues/388/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 200 patch-comment-200.json"
LOGHAS=('- [x] `## Design` written' '- [ ] Real `tea api`' '- 2026-12-15: implementer done' '- 2026-12-14: worktree created')
t status-update 0 "$url201" "GET user
$q_comments
PATCH $o/issues/comments/8069" -- status 388 --check 2 -- "implementer done"

mk status-create
ROUTES="$r_user
$r_comments
$r_issue
$r_post"
LOGHAS=('<!-- flow:status -->' '- [x] A design note for' '- [ ] One sub-issue per row' '- 2026-12-15: started')
t status-create 0 "$url201" "GET user
$q_comments
$q_issue
$q_post" -- status 388 --check 1 started

mk status-other-user
ROUTES="$r_user
GET $o/issues/388/comments 200 comments-flow-other-user.json
$r_issue
$r_post"
t status-other-user 0 "$url201" "GET user
$q_comments
$q_issue
$q_post" -- status 388 started

mk status-check-range
ROUTES="$r_user
GET $o/issues/388/comments 200 comments-flow.json"
t status-check-range 1 "devflow: --check 9: the status comment has 3 criteria" "GET user
$q_comments" -- status 388 --check 9 -- "done"

mk status-patch-404
ROUTES="$r_user
GET $o/issues/388/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 404 err-404.json"
t status-patch-404 1 "devflow: PATCH $o/issues/comments/8069: HTTP 404: not found" "GET user
$q_comments
PATCH $o/issues/comments/8069" -- status 388 "done"

mk status-no-line
ROUTES=""
t status-no-line 2 "*the following arguments are required: line" "" -- status 388

# ---- the pure text functions ----
if python3 -I "$fxdir/../../test_devflow.py" >"$fx/unit.log" 2>&1; then echo "ok   unit tests"; else bad unit-tests "$(cat "$fx/unit.log")"; fi

H=fab595344cd038c08e39af4e5c8104a68beb194e
q_pull="GET $o/pulls/390"
q_issue390="GET $o/issues/390"
q_planned="$q_pull
$q_issue390"
f1="GET $o/pulls/390/files?limit=50&page=1"
q_status="GET $o/commits/$H/status"
q_merge="POST $o/pulls/390/merge"
q_comment="PATCH $o/issues/comments/8069"
r_status="GET $o/commits/$H/status 200 status-395.json"
r_status_comment="GET user 200 user.json
GET $o/issues/390/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 200 patch-comment-200.json"
q_status_comment="GET user
GET $o/issues/390/comments
$q_comment"
merged_sha=$H
# the requests of a merge that gets through, after the class check (and with a WIP title to drop)
q_merge_asked="$q_pull
$q_status
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment"
q_merge_all="$q_planned
$q_status
PATCH $o/pulls/390
$q_pull
$q_merge
$q_pull
$q_status_comment"

# merge_routes <first pull> <ready pull> [extra routes]: the PR as devflow reads it before and after dropping WIP:
merge_routes() {
    ROUTES="GET $o/issues/390 200 issue-390-merge-agent.json
GET $o/pulls/390 200 $1
GET $o/pulls/390 200 $2
GET $o/pulls/390 200 pull-390-merged.json
$r_status
PATCH $o/pulls/390 201 $2
POST $o/pulls/390/merge 200 merge-200.txt
$r_status_comment
${3:-}"
}
merged_ok() { # merged_ok <case>: the worktree and the branch are gone
    [ ! -e "$repo/.claude/worktrees/390-harness-log" ] || bad "$1" "the worktree is still there"
    ! git -C "$repo" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad "$1" "the branch is still there"
}
merged_kept() { # merged_kept <case>: nothing was removed
    [ -e "$repo/.claude/worktrees/390-harness-log" ] || bad "$1" "the worktree was removed"
    git -C "$repo" rev-parse --verify -q refs/heads/390-harness-log >/dev/null || bad "$1" "the branch was removed"
}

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

# ---- ready ----
body=$fx/pr.md
printf 'Closes #388\n\n## What\n\n- x\n' >"$body"
q_ready="GET $o/issues/388
POST $o/pulls
GET user
$q_comments
$q_post"
r_ready="$r_issue
POST $o/pulls 201 post-pull-201.json
$r_user
$r_comments
$r_post"

mk ready-ok
mkbranch 388-paved-road
ROUTES=$r_ready
LOGHAS=('"base":"main"' '"head":"388-paved-road"' '"title":"WIP: feat(x): a change"' 'draft PR #407 opened')
t ready-ok 0 "407" "$q_ready" -- ready 388 --body-file "$body"
[ "$(git -C "$cbare" rev-parse 388-paved-road)" = "$(git -C "$repo/.claude/worktrees/388-paved-road" rev-parse HEAD)" ] || bad ready-ok "the branch was not pushed"
[ -z "$(git -C "$cbare" tag)" ] || bad ready-ok "a tag was pushed"

mk ready-from-elsewhere
mkbranch 388-paved-road
ROUTES=$r_ready
RUN_IN=$repo/.claude/worktrees/388-paved-road
t ready-from-elsewhere 0 "407" "$q_ready" -- ready 388 --body-file "$body"

mk ready-merge-agent
mkbranch 388-paved-road
ROUTES="GET $o/issues/388 200 issue-388-merge-agent.json"
t ready-merge-agent 1 "devflow: the plan of issue 388 says Merge: agent, so $body needs the line 'Merge: agent (agreed in plan)'" "$q_issue" -- ready 388 --body-file "$body"
git -C "$cbare" rev-parse -q --verify refs/heads/388-paved-road >/dev/null && bad ready-merge-agent "the branch was pushed"

mk ready-merge-agent-ok
mkbranch 388-paved-road
printf 'Closes #388\n\nMerge: agent (agreed in plan)\n' >"$fx/pr-agent.md"
ROUTES="GET $o/issues/388 200 issue-388-merge-agent.json
POST $o/pulls 201 post-pull-201.json
$r_user
$r_comments
$r_post"
LOGHAS=('Merge: agent (agreed in plan)')
t ready-merge-agent-ok 0 "407" "$q_ready" -- ready 388 --body-file "$fx/pr-agent.md"

mk ready-marker-no-agent
mkbranch 388-paved-road
ROUTES=$r_issue
t ready-marker-no-agent 1 "devflow: $fx/pr-agent.md claims 'Merge: agent (agreed in plan)', but the plan of issue 388 has no Merge: agent line" "$q_issue" -- ready 388 --body-file "$fx/pr-agent.md"

mk ready-dirty
mkbranch 388-paved-road
echo x >"$repo/.claude/worktrees/388-paved-road/untracked.txt"
ROUTES=""
t ready-dirty 1 "devflow: $repo/.claude/worktrees/388-paved-road has uncommitted changes" "" -- ready 388 --body-file "$body"

mk ready-no-commits
mkbranch 388-paved-road 0
ROUTES=""
t ready-no-commits 1 "devflow: 388-paved-road has no commits beyond origin/main" "" -- ready 388 --body-file "$body"

mk ready-wrong-branch
mkdir -p "$repo/.claude/worktrees"
git -C "$repo" worktree add -q --no-track -b other-branch "$repo/.claude/worktrees/388-x" origin/main
ROUTES=""
t ready-wrong-branch 1 "devflow: $repo/.claude/worktrees/388-x is on branch 'other-branch', not 388-<slug>" "" -- ready 388 --body-file "$body"

mk ready-no-worktree
ROUTES=""
t ready-no-worktree 1 "devflow: expected one worktree .claude/worktrees/388-*, found 0" "" -- ready 388 --body-file "$body"

# ---- ready: the `Standard:` line of a dotfiles PR that changes the agents' config (#416) ----
mkstd() { # mkstd <branch> [path]: a commit on the branch changing <path> (default: a file of the agents' config), with a standard.md
    local w=$repo/.claude/worktrees/$1
    mkdir -p "$w/home/dot_config/agents"
    printf '### rule.one\n\n### rule.two\n' >"$w/home/dot_config/agents/standard.md"
    [ -z "${2:-}" ] || { mkdir -p "$w/$(dirname "$2")" && echo x >"$w/$2"; }
    git -C "$w" add -A
    git -C "$w" commit -q -m "feat(claude): a change to the agents' config"
}
std_msg="devflow: * needs a line 'Standard: <rule-id>, <rule-id>' (IDs of home/dot_config/agents/standard.md) or 'Standard: no repo impact'"
std_ok_routes="$r_issue
POST $o/pulls 201 post-pull-201.json
$r_user
$r_comments
$r_post"

mk ready-standard-missing
mkbranch 388-paved-road
mkstd 388-paved-road
ROUTES=""
t ready-standard-missing 1 "$std_msg" "" -- ready 388 --body-file "$body"
git -C "$cbare" rev-parse -q --verify refs/heads/388-paved-road >/dev/null && bad ready-standard-missing "the branch was pushed"

mk ready-standard-templates
mkbranch 388-paved-road
mkstd 388-paved-road home/dot_config/agents/skills/makefile/templates/x.mk
ROUTES=""
t ready-standard-templates 1 "$std_msg" "" -- ready 388 --body-file "$body"

mk ready-standard-dot-claude
mkbranch 388-paved-road
mkstd 388-paved-road home/dot_claude/hooks/x.sh
ROUTES=""
t ready-standard-dot-claude 1 "$std_msg" "" -- ready 388 --body-file "$body"

mk ready-standard-unknown
mkbranch 388-paved-road
mkstd 388-paved-road
printf 'Closes #388\n\nStandard: rule.one, rule.three, rule.four\n' >"$fx/pr-std.md"
ROUTES=""
t ready-standard-unknown 1 "devflow: $fx/pr-std.md: 'Standard:' names ?'rule.three', 'rule.four'?, which standard.md has no rule for*" "" -- ready 388 --body-file "$fx/pr-std.md"
git -C "$cbare" rev-parse -q --verify refs/heads/388-paved-road >/dev/null && bad ready-standard-unknown "the branch was pushed"

mk ready-standard-no-impact
mkbranch 388-paved-road
mkstd 388-paved-road
printf 'Closes #388\n\nStandard: no repo impact\n' >"$fx/pr-std.md"
ROUTES=$std_ok_routes
t ready-standard-no-impact 0 "407" "$q_ready" -- ready 388 --body-file "$fx/pr-std.md"

mk ready-standard-ids
mkbranch 388-paved-road
mkstd 388-paved-road
printf 'Closes #388\n\nStandard: rule.one, rule.two\n' >"$fx/pr-std.md"
ROUTES=$std_ok_routes
t ready-standard-ids 0 "407" "$q_ready" -- ready 388 --body-file "$fx/pr-std.md"

mk ready-standard-not-needed
mkbranch 388-paved-road
ROUTES=$std_ok_routes
t ready-standard-not-needed 0 "407" "$q_ready" -- ready 388 --body-file "$body"

mk ready-standard-other-repo https://git.example.org/cwchen-twn/other.git
mkbranch 388-paved-road
mkstd 388-paved-road
ROUTES=${std_ok_routes//dotfiles/other}
t ready-standard-other-repo 0 "407" "${q_ready//dotfiles/other}" -- ready 388 --body-file "$body"

mk ready-no-closes
mkbranch 388-paved-road
printf 'no closing line\n' >"$fx/pr-bad.md"
ROUTES=""
t ready-no-closes 1 "devflow: $fx/pr-bad.md lacks the line 'Closes #388'" "" -- ready 388 --body-file "$fx/pr-bad.md"

mk ready-no-number
mkbranch 388-paved-road
ROUTES="$r_issue
POST $o/pulls 201 post-pull-201-nonumber.json"
t ready-no-number 1 "devflow: the PR was created but the answer has no usable number (None): look it up by hand" "$q_issue
POST $o/pulls" -- ready 388 --body-file "$body"

mk ready-pr-exists
mkbranch 388-paved-road
ROUTES="$r_issue
POST $o/pulls 409 err-409-content-version.json"
t ready-pr-exists 1 "devflow: POST $o/pulls: HTTP 409: the issue is already changed" "$q_issue
POST $o/pulls" -- ready 388 --body-file "$body"

# ---- ci-wait ----
mk ci-success
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/commits/$H/status 200 status-395.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$H
t ci-success 0 "success" "$q_pull
$q_status
$q_status
$q_status" -- ci-wait 390

# the real shapes of this PR's own life (#407): an open draft PR, its pending status and its run in progress
S=e41bcee9d0d2916ec5b829f51169bb62b1b78c21
q407="GET $o/pulls/407"
qs407="GET $o/commits/$S/status"
mk ci-real-pending
ROUTES="GET $o/pulls/407 200 pull-407-open.json
GET $o/commits/$S/status 200 status-407-pending.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0 DEVFLOW_CI_POLLS=3)
WANT_PREV=$S
t ci-real-pending 0 "timeout" "$q407
$qs407
$qs407
$qs407" -- ci-wait 407

mk ci-real-success
ROUTES="GET $o/pulls/407 200 pull-407-open.json
GET $o/commits/$S/status 200 status-407-pending.json
GET $o/commits/$S/status 200 status-407-success.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$S
t ci-real-success 0 "success" "$q407
$qs407
$qs407" -- ci-wait 407

mk merge-real-pending
mkbranch 402-flow
ROUTES="GET $o/pulls/407 200 pull-407-open.json
GET $o/issues/402 200 issue-402-merge-agent.json
GET $o/commits/$S/status 200 status-407-pending.json"
t merge-real-pending 1 "devflow: PR 407: CI is pending on $S" "$q407
GET $o/issues/402
$qs407" -- merge 407

mk ci-failure
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-failure.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$H
t ci-failure 0 "failure" "$q_pull
$q_status" -- ci-wait 390

mk ci-no-ci
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-empty.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$H
t ci-no-ci 0 "no-ci" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390

mk ci-timeout
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-407-pending.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0 DEVFLOW_CI_POLLS=4)
WANT_PREV=$H
t ci-timeout 0 "timeout" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390

mk ci-push-ok
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-only.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
t ci-push-ok 1 "error" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390
grep -qF "though its 1 run(s) succeeded: run \`devflow merge-asked <pr>\` if the user agrees" "$fx/ci-push-ok/out" || bad ci-push-ok "the message is missing"

mk ci-push-failed
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-failed.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$H
t ci-push-failed 0 "failure" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390

mk ci-push-running
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-push-running.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0 DEVFLOW_CI_POLLS=4)
WANT_PREV=$H
t ci-push-running 0 "timeout" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390

mk ci-warning
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-warning.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
WANT_PREV=$H
t ci-warning 0 "failure" "$q_pull
$q_status" -- ci-wait 390

mk ci-no-status-context
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-395.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
t ci-no-status-context 1 "error" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390
grep -qF "no (pull_request) status on $H, though its 2 run(s) succeeded" "$fx/ci-no-status-context/out" || bad ci-no-status-context "the message is missing"

mk ci-unexpected
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-weird.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
t ci-unexpected 1 "error" "$q_pull
$q_status" -- ci-wait 390
grep -qF "devflow: unexpected AttributeError" "$fx/ci-unexpected/out" || bad ci-unexpected "no message before the word"

mk ci-malformed-runs
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-nostatuses.json
GET $o/actions/runs?head_sha=$H 200 runs-malformed.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
t ci-malformed-runs 1 "error" "$q_pull
$q_status
$q_status
$q_status
GET $o/actions/runs?head_sha=$H" -- ci-wait 390

mk ci-error
ROUTES="GET $o/pulls/390 404 err-404.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0)
t ci-error 1 "error" "$q_pull" -- ci-wait 390

mk ci-cwd
mkbranch 390-harness-log 0
ROUTES="GET $o/pulls/390 200 pull-open-planned.json
GET $o/commits/$H/status 200 status-395.json"
EXTRA_ENV=(DEVFLOW_CI_INTERVAL=0 FAKE_TEA_CWD="$fx/ci-cwd/cwd")
RUN_IN=$repo/.claude/worktrees/390-harness-log
t ci-cwd 0 "success" "$q_pull
$q_status" -- ci-wait 390
[ "$(sort -u "$fx/ci-cwd/cwd")" = "$repo" ] || bad ci-cwd "ci-wait ran from $(sort -u "$fx/ci-cwd/cwd" | tr '\n' ' ')instead of the main checkout"

# a TERM prints `killed` as the last word
mk ci-killed
printf '%s\n' "GET $o/pulls/390 200 pull-open-planned.json" "GET $o/commits/$H/status 200 status-nostatuses.json" >"$fx/ci-killed/routes"
(cd "$repo" && exec env PATH="$fx/bin:$PATH" FAKE_TEA_ROUTES="$fx/ci-killed/routes" FAKE_TEA_LOG="$fx/ci-killed/log" \
    DEVFLOW_CI_INTERVAL=30 python3 -I "$script" ci-wait 390) >"$fx/ci-killed/out" 2>&1 &
pid=$!
for _ in $(seq 100); do
    [ "$(wc -l <"$fx/ci-killed/log")" -ge 2 ] && break
    sleep 0.1
done
kill -TERM "$pid"
rc=0
wait "$pid" || rc=$?
if [ "$rc" != 143 ] || [ "$(tail -n 1 "$fx/ci-killed/out")" != killed ]; then
    bad ci-killed "exit $rc, output: $(cat "$fx/ci-killed/out")"
else
    echo "ok   ci-killed"
fi

# ---- lessons ----
mk lessons-list
ROUTES="GET $o/pulls/390 200 pull-lessons.json"
t lessons-list 0 '[{"n": 1, "text": "First lesson, continued on a second line."}, {"n": 2, "text": "Second lesson"}]' "$q_pull" -- lessons 390

mk lessons-none
ROUTES="GET $o/pulls/390 200 pull-lessons-none.json"
t lessons-none 0 '[]' "$q_pull" -- lessons 390

mk lessons-nosection
ROUTES="GET $o/pulls/390 200 pull-lessons-nosection.json"
t lessons-nosection 1 "devflow: PR 390 has no ## Lessons section" "$q_pull" -- lessons 390

mk lessons-filed
ROUTES="GET $o/pulls/390 200 pull-lessons.json
PATCH $o/pulls/390 201 pull-lessons.json"
LOGHAS=('Filed: cwchen-twn/dotfiles#123, cwchen-twn/dotfiles#124' '- Second lesson\n\nFiled:' '## Before merge' '"content_version":2')
t lessons-filed 0 "Filed: cwchen-twn/dotfiles#123, cwchen-twn/dotfiles#124" "$q_pull
PATCH $o/pulls/390" -- lessons 390 --filed cwchen-twn/dotfiles#123 cwchen-twn/dotfiles#124

mk lessons-filed-bad
ROUTES="GET $o/pulls/390 200 pull-lessons.json"
t lessons-filed-bad 2 "devflow: 'x;id' is not <owner>/<repo>#<n>" "$q_pull" -- lessons 390 --filed 'x;id'

mk lessons-filed-409
ROUTES="GET $o/pulls/390 200 pull-lessons.json
PATCH $o/pulls/390 409 err-409-content-version.json"
t lessons-filed-409 1 "devflow: PATCH $o/pulls/390: HTTP 409: the issue is already changed" "$q_pull
PATCH $o/pulls/390
$q_pull
PATCH $o/pulls/390" -- lessons 390 --filed a/b#1

# ---- body ----
# The request bodies are checked whole (EXACT): the fake tea logs them as JSON with sorted keys. Text in them is the
# JSON form, so a newline is a backslash and n.
infile() { printf '%b' "$2" >"$fx/$1/in.md"; } # infile <case> <text, escapes expanded>: the case's --from file
pq="GET $o/pulls/407"
iq="GET $o/issues/388"
ip="PATCH $o/issues/388"
cq="GET $o/issues/comments/8174"
cp="PATCH $o/issues/comments/8174"
b_head='## Plan\n\nthe plan\n\n```md\n## Design\n```\n\n'
b_old='## Design\n\nold design\n\n'
b_new='## Design\n\nnew design\n\n'
b_ref='## Reference\n\nref\n'
r_isec="GET $o/issues/388 200 issue-388-sections.json"
r_ipatch="PATCH $o/issues/388 201 patch-issue-sections-201.json"

mk body-replace
infile body-replace '## Design\n\nnew design\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
t body-replace 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-replace/in.md"

mk body-append
infile body-append '## Added\n\nadded text\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_old## Added\n\nadded text\n\n$b_ref\",\"content_version\":5}"
t body-append 0 7 "$iq
$ip" -- body issue 388 --section '## Added' --from "$fx/body-append/in.md"

mk body-fenced-heading-is-not-a-section
infile body-fenced-heading-is-not-a-section '## Plan\n\nnew plan\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"## Plan\n\nnew plan\n\n$b_old$b_ref\",\"content_version\":5}"
t body-fenced-heading-is-not-a-section 0 7 "$iq
$ip" -- body issue 388 --section '## Plan' --from "$fx/body-fenced-heading-is-not-a-section/in.md"

mk body-stdin
printf '## Design\n\nnew design\n' >"$fx/body-stdin/in.md"
STDIN=$fx/body-stdin/in.md
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
t body-stdin 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from -

mk body-nochange
infile body-nochange '## Design\n\nold design\n'
ROUTES="$r_isec"
EXACT="$iq"
t body-nochange 0 5 "$iq" -- body issue 388 --section '## Design' --from "$fx/body-nochange/in.md"

mk body-issue-real
infile body-issue-real '## Details\n\nthe real capture, its section replaced\n'
ROUTES="GET $o/issues/408 200 issue-408.json
PATCH $o/issues/408 201 patch-issue-408-201.json"
LOGHAS=('"content_version":0' '{"body":"## Details\n\nthe real capture, its section replaced\n\n## Challenge\n')
t body-issue-real 0 1 "GET $o/issues/408
PATCH $o/issues/408" -- body issue 408 --section '## Details' --from "$fx/body-issue-real/in.md"

mk body-pr-replace
infile body-pr-replace '## Lessons\n\n- a lesson\n'
ROUTES="GET $o/pulls/407 200 pull-407-sections.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\n## What\n\nsix words changed here\n\n## Lessons\n\n- a lesson\n\",\"content_version\":3}"
t body-pr-replace 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## Lessons' --from "$fx/body-pr-replace/in.md"

mk body-pr-append
infile body-pr-append '## Notes\n\nnote\n'
ROUTES="GET $o/pulls/407 200 pull-407-sections.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\n## What\n\nsix words changed here\n\n## Lessons\n\nnone\n\n## Notes\n\nnote\n\",\"content_version\":3}"
t body-pr-append 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## Notes' --from "$fx/body-pr-append/in.md"

mk body-pr-real
infile body-pr-real '## What\n\nthe real capture, its body replaced\n'
ROUTES="GET $o/pulls/407 200 pull-407-open.json
PATCH $o/pulls/407 201 patch-pull-412-201.json"
EXACT="$pq
PATCH $o/pulls/407 {\"body\":\"Closes #402\n\nMerge: agent (agreed in plan)\n\n## What\n\nthe real capture, its body replaced\n\",\"content_version\":0}"
t body-pr-real 0 1 "$pq
PATCH $o/pulls/407" -- body pr 407 --section '## What' --from "$fx/body-pr-real/in.md"

# the real PR of this command, its body edited by the command itself
mk body-pr-412
infile body-pr-412 '## Testing done\n\nthe real capture, its section replaced\n'
ROUTES="GET $o/pulls/412 200 pull-412.json
PATCH $o/pulls/412 201 patch-pull-412-201.json"
LOGHAS=('"content_version":0' '{"body":"## Testing done\n\nthe real capture, its section replaced\n\n## Lessons\n')
t body-pr-412 0 1 "GET $o/pulls/412
PATCH $o/pulls/412" -- body pr 412 --section '## Testing done' --from "$fx/body-pr-412/in.md"

mk body-pr-200
infile body-pr-200 '## Testing done\n\ntext\n'
ROUTES="GET $o/pulls/412 200 pull-412.json
PATCH $o/pulls/412 200 patch-pull-412-201.json"
t body-pr-200 1 "devflow: PATCH $o/pulls/412: HTTP 200" "GET $o/pulls/412
PATCH $o/pulls/412" -- body pr 412 --section '## Testing done' --from "$fx/body-pr-200/in.md"

# a 409: the retry is built from the re-read body and version (the second answer for the same GET), not the first
mk body-409-ok
infile body-409-ok '## Design\n\nnew design\n'
ROUTES="$r_isec
GET $o/issues/388 200 issue-388-sections-moved.json
PATCH $o/issues/388 409 err-409-content-version.json
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}
$iq
$ip {\"body\":\"## Plan\n\nthe plan, edited by another session\n\n\`\`\`md\n## Design\n\`\`\`\n\n$b_new$b_ref\",\"content_version\":6}"
t body-409-ok 0 7 "$iq
$ip
$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-409-ok/in.md"

mk body-409-twice
infile body-409-twice '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 409 err-409-content-version.json"
t body-409-twice 1 "devflow: PATCH $o/issues/388: HTTP 409: the issue is already changed" "$iq
$ip
$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-409-twice/in.md"

mk body-409-then-dup
infile body-409-then-dup '## Design\n\nnew design\n'
ROUTES="$r_isec
GET $o/issues/388 200 issue-388-dup.json
PATCH $o/issues/388 409 err-409-content-version.json"
t body-409-then-dup 1 "devflow: issue 388 has the heading '## Design' more than once" "$iq
$ip
$iq" -- body issue 388 --section '## Design' --from "$fx/body-409-then-dup/in.md"

mk body-404
infile body-404 '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 404 err-404.json"
t body-404 1 "devflow: GET $o/issues/388: HTTP 404: not found" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-404/in.md"

mk body-dup-heading
infile body-dup-heading '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-dup.json"
t body-dup-heading 1 "devflow: issue 388 has the heading '## Design' more than once" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-dup-heading/in.md"

mk body-unclosed-target
infile body-unclosed-target '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-unclosed.json"
t body-unclosed-target 1 "devflow: issue 388 has an unclosed fenced block: its section ends can't be trusted" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-unclosed-target/in.md"

# devflow merge acts on the plan's Merge: line, so devflow body (allowed without a prompt) never writes one
mk body-merge-line
infile body-merge-line '## Plan\n\nnew plan\n\nMerge: agent (low risk)\n'
ROUTES="$r_isec"
t body-merge-line 1 "devflow: the edit would add, change or drop a 'Merge:' or attribution line of issue 388: *" "$iq" -- body issue 388 --section '## Plan' --from "$fx/body-merge-line/in.md"

mk body-patch-nover
infile body-patch-nover '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 201 patch-issue-nover-201.json"
t body-patch-nover 1 "devflow: issue 388: the answer has no integer content_version" "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-patch-nover/in.md"

mk body-patch-strver
infile body-patch-strver '## Design\n\nnew design\n'
ROUTES="$r_isec
PATCH $o/issues/388 201 patch-issue-strver-201.json"
t body-patch-strver 1 "devflow: issue 388: the answer has no integer content_version" "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-patch-strver/in.md"

mk body-read-nover
infile body-read-nover '## Design\n\nnew design\n'
ROUTES="GET $o/issues/388 200 issue-388-nover.json"
t body-read-nover 1 "devflow: issues/388: the answer has no integer content_version" "$iq" -- body issue 388 --section '## Design' --from "$fx/body-read-nover/in.md"

# refusals of the input: nothing is requested at all
refuse() { # refuse <case> <message> <printf format of the input> <devflow args after --section>
    mk "$1"
    infile "$1" "$3"
    ROUTES=""
    t "$1" 1 "devflow: $2" "" -- body issue 388 --section '## Design' --from "$fx/$1/in.md"
}
refuse body-empty "the input is empty" ''
refuse body-blank "the input is empty" ' \n\n\t\n'
refuse body-mismatch "the first line of the input is '## Other', not the --section heading '## Design'" '## Other\n\ntext\n'
refuse body-leading-blank "the first line of the input is '', not the --section heading '## Design'" '\n## Design\n\ntext\n'
refuse body-prefix-heading "the first line of the input is '## Design notes', not the --section heading '## Design'" '## Design notes\n\ntext\n'
refuse body-heading-only "the input is only the heading: there is no text under it" '## Design\n\n\n'
refuse body-two-sections "the input holds another heading of level 1 or 2 outside a fence: one section per call" '## Design\n\ntext\n\n## Other\n\nmore\n'
refuse body-level-one "the input holds another heading of level 1 or 2 outside a fence: one section per call" '## Design\n\ntext\n\n# Top\n'
refuse body-unclosed-input "the input has an unclosed fenced block" '## Design\n\n```\ntext\n'
mk body-fenced-input-ok
infile body-fenced-input-ok '## Design\n\n```md\n## Inside\n```\n\n### Sub\n\ntext\n'
ROUTES="$r_isec
$r_ipatch"
EXACT="$iq
$ip {\"body\":\"$b_head## Design\n\n\`\`\`md\n## Inside\n\`\`\`\n\n### Sub\n\ntext\n\n$b_ref\",\"content_version\":5}"
t body-fenced-input-ok 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-fenced-input-ok/in.md"

mk body-missing-file
ROUTES=""
t body-missing-file 1 "devflow: --from $fx/body-missing-file/nope.md: [Errno 2] No such file or directory: '$fx/body-missing-file/nope.md'" "" -- body issue 388 --section '## Design' --from "$fx/body-missing-file/nope.md"

for sec in '### Design' 'Design' '## ' '##Design' '## Design ' $'## Design\n## Two'; do
    n=body-section-$(printf '%s' "$sec" | tr -c 'A-Za-z0-9' '_')
    mk "$n"
    infile "$n" '## Design\n\ntext\n'
    ROUTES=""
    t "$n" 2 "devflow: --section * is not one level 2 heading line*" "" -- body issue 388 --section "$sec" --from "$fx/$n/in.md"
done

# a comment: the user, the comment's own URL, and only the body in the PATCH (no content_version)
r_user="GET user 200 user.json"
r_c="GET $o/issues/comments/8174 200 comment-8174.json"
r_cp="PATCH $o/issues/comments/8174 200 patch-comment-8174-200.json"
curl8174=https://git.chenantunez.com/cwchen-twn/dotfiles/issues/388#issuecomment-8174

mk body-comment-replace
infile body-comment-replace '## Notes\n\nnew notes\n'
ROUTES="$r_user
$r_c
$r_cp"
EXACT="GET user
$cq
$cq
$cp {\"body\":\"intro\n\n## Notes\n\nnew notes\n\n## Other\n\nkeep\n\"}"
t body-comment-replace 0 "$curl8174" "GET user
$cq
$cq
$cp" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-replace/in.md"

mk body-comment-append
infile body-comment-append '## Added\n\nmore\n'
ROUTES="$r_user
$r_c
$r_cp"
EXACT="GET user
$cq
$cq
$cp {\"body\":\"intro\n\n## Notes\n\nold notes\n\n## Other\n\nkeep\n\n## Added\n\nmore\n\"}"
t body-comment-append 0 "$curl8174" "GET user
$cq
$cq
$cp" -- body issue 388 --comment 8174 --section '## Added' --from "$fx/body-comment-append/in.md"

# another session edits the comment between the two reads: nothing is written
mk body-comment-moved
infile body-comment-moved '## Notes\n\nnew notes\n'
ROUTES="$r_user
$r_c
GET $o/issues/comments/8174 200 comment-8174-moved.json"
t body-comment-moved 1 "devflow: comment 8174 changed while it was being edited: run it again" "GET user
$cq
$cq" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-moved/in.md"

mk body-comment-nochange
infile body-comment-nochange '## Notes\n\nold notes\n'
ROUTES="$r_user
$r_c"
t body-comment-nochange 0 "$curl8174" "GET user
$cq" -- body issue 388 --comment 8174 --section '## Notes' --from "$fx/body-comment-nochange/in.md"

mk body-comment-pr
infile body-comment-pr '## Notes\n\nnew notes\n'
ROUTES="$r_user
GET $o/issues/comments/1508 200 comment-1508-pr.json
PATCH $o/issues/comments/1508 200 patch-comment-1508-200.json"
LOGHAS=('(it was detected twice).\n\n## Notes\n\nnew notes"}')
t body-comment-pr 0 "https://git.chenantunez.com/cwchen-twn/dotfiles/pulls/22#issuecomment-1508" "GET user
GET $o/issues/comments/1508
GET $o/issues/comments/1508
PATCH $o/issues/comments/1508" -- body pr 22 --comment 1508 --section '## Notes' --from "$fx/body-comment-pr/in.md"

refuse_comment() { # refuse_comment <case> <comment fixture> <message> <kind> <number> [id]
    mk "$1"
    infile "$1" '## Notes\n\nnew notes\n'
    ROUTES="$r_user
GET $o/issues/comments/${6:-8174} 200 $2"
    t "$1" 1 "devflow: $3" "GET user
GET $o/issues/comments/${6:-8174}" -- body "$4" "$5" --comment "${6:-8174}" --section '## Notes' --from "$fx/$1/in.md"
}
refuse_comment body-comment-other-user comment-8174-other-user.json "comment 8174 was not written by cwchen-twn" issue 388
refuse_comment body-comment-other-issue comment-8174.json "comment 8174 does not belong to issue 1388" issue 1388
refuse_comment body-comment-longer-number comment-8174-issue-1388.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-other-repo comment-8174-other-repo.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-url-suffix comment-8174-issue-suffix.json "comment 8174 does not belong to issue 388" issue 388
refuse_comment body-comment-of-a-pr-as-issue comment-1508-pr.json "comment 1508 does not belong to issue 22" issue 22 1508
refuse_comment body-comment-of-an-issue-as-pr comment-8174.json "comment 8174 does not belong to pr 407" pr 407
refuse_comment body-comment-id-differs comment-8174.json "comment 8175 does not belong to issue 388" issue 388 8175

# usage errors: nothing is requested
usage() { # usage <case> <message glob> <devflow args>
    local n=$1 m=$2
    shift 2
    mk "$n"
    ROUTES=""
    t "$n" 2 "$m" "" -- "$@"
}
usage body-usage-zero "devflow: the issue or PR number must be positive" body issue 0 --section '## Design' --from x
usage body-usage-comment-zero "devflow: the comment id must be positive" body issue 388 --comment 0 --section '## Design' --from x
usage body-usage-kind "devflow body: error: argument kind: invalid choice*" body epic 388 --section '## Design' --from x
usage body-usage-abbrev "devflow body: error: the following arguments are required: --from" body issue 388 --section '## Design' --fro x
usage body-usage-nofrom "devflow body: error: the following arguments are required: --from" body issue 388 --section '## Design'

# ---- another repo: `devflow issue` and --repo (#427) ----
d=repos/cwchen-twn/catopia-deskhud
rq="GET $d"
r_repo="GET $d 200 repo-catopia-deskhud-example.json"
r_prepo="POST $d/issues 201 post-issue-deskhud-201.json"
r_patch="PATCH $d/issues/23 201 patch-issue-deskhud-201.json"
nowrite() { # nowrite <case>: the case's request log holds no POST, PATCH, PUT or DELETE
    if grep -qE '^(POST|PATCH|PUT|DELETE) ' "$fx/$1/log"; then bad "$1" "a write was requested: $(cat "$fx/$1/log")"; fi
}
nodeskhud() { # nodeskhud <case>: nothing was requested under the other repo
    if grep -qF "$d" "$fx/$1/log"; then bad "$1" "a request went to the other repo: $(cat "$fx/$1/log")"; fi
}
nodotfiles() { # nodotfiles <case>: nothing was requested under this checkout's own repo
    if grep -qF "$o" "$fx/$1/log"; then bad "$1" "a request went to the current repo: $(cat "$fx/$1/log")"; fi
}
printf '## Description\n\nthe bug\n\n```md\n## Fenced\n```\n' >"$fx/issue-body.md"
printf '# Title only\n\n```md\n## Description\n```\n' >"$fx/issue-body-fenced.md"
printf 'no heading at all\n' >"$fx/issue-body-none.md"

mk issue-ok
ROUTES="$r_repo
$r_user
$r_prepo
$r_patch"
EXACT="$rq
GET user
POST $d/issues {\"assignees\":[\"cwchen-twn\"],\"body\":\"## Description\n\nthe bug\n\n\`\`\`md\n## Fenced\n\`\`\`\n\",\"title\":\"A bug\"}
PATCH $d/issues/23 {\"content_version\":0,\"projects\":[2]}"
t issue-ok 0 23 "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title "A bug" --body-file "$fx/issue-body.md"
nodotfiles issue-ok

mk issue-stdin
ROUTES="$r_repo
$r_user
$r_prepo
$r_patch"
STDIN=$fx/issue-body.md
t issue-stdin 0 23 "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title "A bug" --body-file -

# refused before any request: the title and the body
bad_in() { # bad_in <case> <message glob> <devflow args after `issue cwchen-twn/catopia-deskhud`>
    local n=$1 m=$2
    shift 2
    mk "$n"
    ROUTES=""
    t "$n" 2 "$m" "" -- issue cwchen-twn/catopia-deskhud "$@"
}
bad_in issue-empty-title "devflow: --title is empty or has a line break" --title " " --body-file "$fx/issue-body.md"
bad_in issue-newline-title "devflow: --title is empty or has a line break" --title $'a\nb' --body-file "$fx/issue-body.md"
bad_in issue-no-description "devflow: the body has no '## Description' heading*" --title T --body-file "$fx/issue-body-none.md"
bad_in issue-fenced-description "devflow: the body has no '## Description' heading*" --title T --body-file "$fx/issue-body-fenced.md"
bad_in issue-no-file "devflow: --body-file $fx/nope.md: *" --title T --body-file "$fx/nope.md"
bad_in issue-no-title "devflow issue: error: the following arguments are required: --title" --body-file "$fx/issue-body.md"

# a malformed or unknown owner/repo: exit 2, no request at all (or only the lookup), never a write
for spec in a a/b/c 'a;id/b' ../x 'cwchen-twn/..' https://host/a/b 'a b/c' '' 'cwchen-twn/x$(id)'; do
    k=$((${k:-0} + 1))
    n=issue-badrepo-$k
    mk "$n"
    ROUTES=""
    t "$n" 2 "devflow: '$spec' is not <owner>/<repo>*" "" -- issue "$spec" --title T --body-file "$fx/issue-body.md"
done

mk issue-unknown-owner
ROUTES=""
t issue-unknown-owner 2 "devflow: no board for owner stranger: add it to BOARDS in devflow" "" -- issue stranger/x --title T --body-file "$fx/issue-body.md"

mk issue-missing-repo
ROUTES="GET repos/cwchen-twn/nope 404 err-404.json"
t issue-missing-repo 2 "devflow: no repo cwchen-twn/nope on git.example.org" "GET repos/cwchen-twn/nope" -- issue cwchen-twn/nope --title T --body-file "$fx/issue-body.md"
nowrite issue-missing-repo

mk issue-wrong-host
ROUTES="GET $d 200 repo-catopia-deskhud.json"
t issue-wrong-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.chenantunez.com', not on origin's host git.example.org*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-wrong-host

mk issue-other-host
ROUTES="GET $d 200 repo-catopia-deskhud-other-host.json"
t issue-other-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.other.example', not*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-other-host

mk issue-archived
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t issue-archived 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-archived

mk issue-noissues
ROUTES="GET $d 200 repo-catopia-deskhud-noissues.json"
t issue-noissues 2 "devflow: cwchen-twn/catopia-deskhud has issues turned off" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-noissues

mk issue-wrongname
ROUTES="GET $d 200 repo-catopia-deskhud-wrongname.json"
t issue-wrongname 2 "devflow: asked for cwchen-twn/catopia-deskhud, the forge answered with 'cwchen-twn/other'" "$rq" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
nowrite issue-wrongname

# the POST went through: a bad answer or a failed board PATCH names the issue, and says it was created
mk issue-post-wrongrepo
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-wrongrepo.json"
t issue-post-wrongrepo 1 "devflow: issue 23 was created, but the answer names the repo 'cwchen-twn/other', not cwchen-twn/catopia-deskhud*" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-nonumber
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-nonumber.json"
t issue-post-nonumber 1 "devflow: an issue may be created in cwchen-twn/catopia-deskhud, but the answer has no number*" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-200
ROUTES="$r_repo
$r_user
POST $d/issues 200 post-issue-deskhud-201.json"
t issue-post-200 1 "devflow: POST $d/issues: HTTP 200: an issue may be created in cwchen-twn/catopia-deskhud, check the repo before a rerun" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-fails
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 404 err-404.json"
t issue-board-fails 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (PATCH $d/issues/23: HTTP 404: not found): don't run \`devflow issue\` again*" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-missing
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 post-issue-deskhud-201.json"
t issue-board-missing 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the board PATCH answered without project 2): don't run \`devflow issue\` again*" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-noassignee
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-noassignee.json
$r_patch"
t issue-post-noassignee 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created and boarded, but the answer does not list cwchen-twn as assignee: don't run \`devflow issue\` again" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-4xx
ROUTES="$r_repo
$r_user
POST $d/issues 404 err-404.json"
t issue-post-4xx 1 "devflow: POST $d/issues: HTTP 404: not found" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-post-tea-exit
ROUTES="$r_repo
$r_user"
t issue-post-tea-exit 1 "devflow: POST $d/issues: tea exited 99*an issue may be created in cwchen-twn/catopia-deskhud, check the repo before a rerun" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

# after the POST, every failure of the board step names the issue and says not to rerun
mk issue-board-nover
ROUTES="$r_repo
$r_user
POST $d/issues 201 post-issue-deskhud-nover.json"
t issue-board-nover 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (see the message above): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"
grep -qF "devflow: issues/23: the answer has no integer content_version" "$fx/issue-board-nover/out" || bad issue-board-nover "the first message is missing"

mk issue-board-empty
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 patch-issue-empty.txt"
t issue-board-empty 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the answer is malformed: *): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

mk issue-board-list
ROUTES="$r_repo
$r_user
$r_prepo
PATCH $d/issues/23 201 patch-issue-list.json"
t issue-board-list 1 "devflow: issue cwchen-twn/catopia-deskhud#23 was created WITHOUT the board (the answer is malformed: *): don't run \`devflow issue\` again, add it by hand" "$rq
GET user
POST $d/issues
PATCH $d/issues/23" -- issue cwchen-twn/catopia-deskhud --title T --body-file "$fx/issue-body.md"

# --repo on body: the issue of the other repo, the comment check against its path; without it, this repo
mk body-repo
infile body-repo '## Design\n\nnew design\n'
EXACT="$rq
GET $d/issues/23
PATCH $d/issues/23 {\"body\":\"$b_head$b_new$b_ref\",\"content_version\":5}"
ROUTES="$r_repo
GET $d/issues/23 200 issue-deskhud-23-sections.json
PATCH $d/issues/23 201 patch-issue-sections-201.json"
t body-repo 0 7 "$rq
GET $d/issues/23
PATCH $d/issues/23" -- body issue 23 --repo cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo/in.md"
nodotfiles body-repo

mk body-repo-equals
infile body-repo-equals '## Design\n\nnew design\n'
ROUTES="$r_repo
GET $d/issues/23 200 issue-deskhud-23-sections.json
PATCH $d/issues/23 201 patch-issue-sections-201.json"
t body-repo-equals 0 7 "$rq
GET $d/issues/23
PATCH $d/issues/23" -- body issue 23 --repo=cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo-equals/in.md"
nodotfiles body-repo-equals

mk body-norepo
infile body-norepo '## Design\n\nnew design\n'
ROUTES="$r_isec
$r_ipatch"
t body-norepo 0 7 "$iq
$ip" -- body issue 388 --section '## Design' --from "$fx/body-norepo/in.md"
nodeskhud body-norepo

# a comment is checked against the target repo's path: a comment of this repo's issue 23 is refused
mk body-repo-comment
infile body-repo-comment '## Notes\n\nnew\n'
ROUTES="$r_repo
$r_user
GET $d/issues/comments/8174 200 comment-8174.json"
t body-repo-comment 1 "devflow: comment 8174 does not belong to issue 23" "$rq
GET user
GET $d/issues/comments/8174" -- body issue 23 --repo cwchen-twn/catopia-deskhud --comment 8174 --section '## Notes' --from "$fx/body-repo-comment/in.md"
nowrite body-repo-comment

mk body-repo-bad
infile body-repo-bad '## Design\n\nnew design\n'
ROUTES=""
t body-repo-bad 2 "devflow: 'a;id/b' is not <owner>/<repo>*" "" -- body issue 23 --repo 'a;id/b' --section '## Design' --from "$fx/body-repo-bad/in.md"
mk body-repo-novalue
ROUTES=""
t body-repo-novalue 2 "devflow body: error: argument --repo: expected one argument" "" -- body issue 23 --section '## Design' --from x --repo
mk body-repo-missing
infile body-repo-missing '## Design\n\nnew design\n'
ROUTES="GET repos/cwchen-twn/nope 404 err-404.json"
t body-repo-missing 2 "devflow: no repo cwchen-twn/nope on git.example.org" "GET repos/cwchen-twn/nope" -- body issue 23 --repo cwchen-twn/nope --section '## Design' --from "$fx/body-repo-missing/in.md"
nowrite body-repo-missing
mk body-repo-wrong-host
infile body-repo-wrong-host '## Design\n\nnew design\n'
ROUTES="GET $d 200 repo-catopia-deskhud.json"
t body-repo-wrong-host 2 "devflow: cwchen-twn/catopia-deskhud is on 'git.chenantunez.com'*" "$rq" -- body issue 23 --repo cwchen-twn/catopia-deskhud --section '## Design' --from "$fx/body-repo-wrong-host/in.md"
nowrite body-repo-wrong-host

# --repo on status: the other repo's issue gets the status comment
mk status-repo
ROUTES="$r_repo
$r_user
GET $d/issues/23/comments 200 comments-empty.json
GET $d/issues/23 200 issue-deskhud-23-sections.json
POST $d/issues/23/comments 201 post-comment-201.json"
t status-repo 0 "$url201" "$rq
GET user
GET $d/issues/23/comments
GET $d/issues/23
POST $d/issues/23/comments" -- status 23 --repo cwchen-twn/catopia-deskhud started
nodotfiles status-repo

mk status-repo-bad
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t status-repo-bad 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- status 23 --repo=cwchen-twn/catopia-deskhud started
nowrite status-repo-bad

mk lessons-repo
ROUTES="$r_repo
GET $d/pulls/390 200 pull-lessons-none.json"
t lessons-repo 0 '[]' "$rq
GET $d/pulls/390" -- lessons 390 --repo cwchen-twn/catopia-deskhud
nodotfiles lessons-repo

# ---- prs: the repo's PRs by state, read-only (#435) ----
t433=$(printf '#433\tmerged\t431-mermaid-zoom-cache\tperf(nvim): <leader>mz opens an unchanged mermaid diagram at once from a cache')
t432=$(printf '#432\tmerged\t427-devflow-other-repos\tfeat(devflow): devflow opens issues in other repos, and body, status and lessons take --repo')
t335=$(printf '#335\tclosed unmerged\t325-guard-worktree-to-be\tWIP: fix(claude): The main-worktree guard lets a command write into the worktree it creates')
t390=$(printf '#390\topen\t390-harness-log\tWIP: feat(claude): The harness logs its own use to a local JSONL file through documented hook events')
pq() { echo "GET $o/pulls?state=$1&limit=50&page=$2"; }
pr() { echo "GET $o/pulls?state=$1&limit=50&page=$2 200 $3"; }
allget() { # allget <case>: every request logged is a GET
    if grep -qvE '^GET ' "$fx/$1/log"; then bad "$1" "a request that is not a GET: $(cat "$fx/$1/log")"; fi
}
outis() { # outis <case> <expected output>
    [ "$(cat "$fx/$1/out")" = "$2" ] || bad "$1" "the output is not the expected one:
$(cat "$fx/$1/out")
expected:
$2"
}

# the default is all: the server is asked for all, the lines come in the server's order
mk prs-all
ROUTES="$(pr all 1 pulls-list-states.json)
$(pr all 2 pulls-empty.json)"
t prs-all 0 "$t335" "$(pq all 1)
$(pq all 2)" -- prs
outis prs-all "$t390
$t433
$t335"
allget prs-all

# open: the server filters open, the rest is kept
mk prs-open
ROUTES="$(pr open 1 pulls-list-states.json)
$(pr open 2 pulls-empty.json)"
t prs-open 0 "$t390" "$(pq open 1)
$(pq open 2)" -- prs --state open
outis prs-open "$t390"
allget prs-open

# merged, unmerged and closed all ask the server for closed and split the answer here
mk prs-merged
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-merged 0 "$t432" "$(pq closed 1)
$(pq closed 2)" -- prs --state merged
outis prs-merged "$t433
$t432"
allget prs-merged

mk prs-unmerged
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-unmerged 0 "$t335" "$(pq closed 1)
$(pq closed 2)" -- prs --state unmerged
outis prs-unmerged "$t335"
allget prs-unmerged

mk prs-closed
ROUTES="$(pr closed 1 pulls-list.json)
$(pr closed 2 pulls-empty.json)"
t prs-closed 0 "$t335" "$(pq closed 1)
$(pq closed 2)" -- prs --state closed
outis prs-closed "$t433
$t432
$t335"
allget prs-closed

# several pages: read until an empty page, the lines in page order
mk prs-pages
ROUTES="$(pr all 1 pulls-prs-p1.json)
$(pr all 2 pulls-prs-p2.json)
$(pr all 3 pulls-empty.json)"
t prs-pages 0 "$t335" "$(pq all 1)
$(pq all 2)
$(pq all 3)" -- prs
outis prs-pages "$t390
$t433
$t432
$t335"
allget prs-pages

# a title's control characters (ESC, BEL, a tab) print as spaces: the answer is the real capture with #390's title
# given an OSC sequence, written in the case's directory (fake-tea reads an absolute fixture path as is)
mk prs-ctrl
python3 -I - "$fxdir/pulls-list-states.json" "$fx/prs-ctrl/pulls-ctrl.json" <<'EOF'
import json, sys
prs = json.load(open(sys.argv[1]))
for pr in prs:
    if pr["number"] == 390:
        pr["title"] = "a\x1b]0;x\x07b\tc"
json.dump(prs, open(sys.argv[2], "w"))
EOF
ROUTES="$(pr open 1 "$fx/prs-ctrl/pulls-ctrl.json")
$(pr open 2 pulls-empty.json)"
t prs-ctrl 0 "#390*" "$(pq open 1)
$(pq open 2)" -- prs --state open
outis prs-ctrl "$(printf '#390\topen\t390-harness-log\ta ]0;x b c')"

# a reader that closes the pipe early (`| head -1`) ends it quietly: exit 0, nothing on stderr. The reader here is
# `true`, which closes the pipe before devflow's first line (it runs fake-tea first), so the write always fails
mk prs-pipe
printf '%s\n' "$(pr all 1 pulls-prs-p1.json)" "$(pr all 2 pulls-empty.json)" >"$fx/prs-pipe/routes"
# set +e: under -e and pipefail a failing devflow would end the subshell before its status is written
(
    set +e
    cd "$repo" && env PATH="$fx/bin:$PATH" FAKE_TEA_ROUTES="$fx/prs-pipe/routes" FAKE_TEA_LOG="$fx/prs-pipe/log" \
        python3 -I "$script" prs 2>"$fx/prs-pipe/err" | true
    echo "${PIPESTATUS[0]}" >"$fx/prs-pipe/rc"
)
if [ "$(cat "$fx/prs-pipe/rc")" != 0 ] || [ -s "$fx/prs-pipe/err" ]; then
    bad prs-pipe "exit $(cat "$fx/prs-pipe/rc"), stderr: $(cat "$fx/prs-pipe/err")"
else
    echo "ok   prs-pipe"
fi

# --limit stops printing and paging at N: the second page is never asked for
mk prs-limit
ROUTES="$(pr all 1 pulls-prs-p1.json)"
t prs-limit 0 "$t433" "$(pq all 1)" -- prs --limit 2
outis prs-limit "$t390
$t433"
allget prs-limit

# a limit that the first page can't fill goes on to the next page and stops there
mk prs-limit-page2
ROUTES="$(pr all 1 pulls-prs-p1.json)
$(pr all 2 pulls-prs-p2.json)"
t prs-limit-page2 0 "$t432" "$(pq all 1)
$(pq all 2)" -- prs --limit 3
outis prs-limit-page2 "$t390
$t433
$t432"
allget prs-limit-page2

# the limit counts the lines kept, not the PRs read
mk prs-limit-filter
ROUTES="$(pr closed 1 pulls-list.json)"
t prs-limit-filter 0 "$t335" "$(pq closed 1)" -- prs --state unmerged --limit 1
outis prs-limit-filter "$t335"

# an empty repo: a note on stderr, exit 0
mk prs-empty
ROUTES="$(pr all 1 pulls-empty.json)"
t prs-empty 0 "devflow: no all pull requests" "$(pq all 1)" -- prs
allget prs-empty

# --repo: the other repo's list, after the repo lookup, even with issues off
mk prs-repo
ROUTES="$r_repo
GET $d/pulls?state=all&limit=50&page=1 200 pulls-list.json
GET $d/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t prs-repo 0 "$t335" "$rq
GET $d/pulls?state=all&limit=50&page=1
GET $d/pulls?state=all&limit=50&page=2" -- prs --repo cwchen-twn/catopia-deskhud
outis prs-repo "$t433
$t432
$t335"
nodotfiles prs-repo
allget prs-repo
mk prs-repo-noissues
ROUTES="GET $d 200 repo-catopia-deskhud-noissues.json
GET $d/pulls?state=all&limit=50&page=1 200 pulls-empty.json"
t prs-repo-noissues 0 "devflow: no all pull requests" "$rq
GET $d/pulls?state=all&limit=50&page=1" -- prs --repo cwchen-twn/catopia-deskhud
mk prs-repo-bad
ROUTES=""
t prs-repo-bad 2 "devflow: 'a;id/b' is not <owner>/<repo>*" "" -- prs --repo 'a;id/b'
mk prs-repo-archived
ROUTES="GET $d 200 repo-catopia-deskhud-archived.json"
t prs-repo-archived 2 "devflow: cwchen-twn/catopia-deskhud is archived*" "$rq" -- prs --repo cwchen-twn/catopia-deskhud
nowrite prs-repo-archived

# a bad argument exits 2 before any request
mk prs-bad-state
ROUTES=""
t prs-bad-state 2 "devflow prs: error: argument --state: invalid choice: 'nope'*" "" -- prs --state nope
mk prs-limit-zero
ROUTES=""
t prs-limit-zero 2 "devflow prs: error: argument --limit: '0' is not a whole number of 1 or more" "" -- prs --limit 0
mk prs-limit-word
ROUTES=""
t prs-limit-word 2 "devflow prs: error: argument --limit: 'many' is not a whole number of 1 or more" "" -- prs --limit many
mk prs-limit-negative
ROUTES=""
t prs-limit-negative 2 "devflow prs: error: argument --limit: '-1' is not a whole number of 1 or more" "" -- prs --limit=-1

# ---- clean: an issue's worktree and branch when its work ends without a merge (#434) ----
cb=325-guard-worktree-to-be
q_plist="GET $o/pulls?state=all&limit=50&page=1"
q_p2="GET $o/pulls?state=all&limit=50&page=2"
r_plist="GET $o/pulls?state=all&limit=50&page=1 200"
c325_comment="GET user 200 user.json
GET $o/issues/325/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 200 patch-comment-200.json"
q_c325="GET user
GET $o/issues/325/comments
PATCH $o/issues/comments/8069"
gone() { # gone <case> <branch>: the worktree and the local branch are gone
    [ ! -e "$repo/.claude/worktrees/$2" ] || bad "$1" "the worktree is still there"
    ! git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch is still there"
}
kept() { # kept <case> <branch>
    [ -e "$repo/.claude/worktrees/$2" ] || bad "$1" "the worktree was removed"
    git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch was removed"
}
pushed() { git -C "$repo/.claude/worktrees/$1" push -q origin "$1"; } # the branch's commit is on the remote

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

# ---- clean --prune: every finished issue branch at once (#454) ----
line() { # line <case> <exact output line>
    grep -qxF -- "$2" "$fx/$1/out" || bad "$1" "the output lacks the line: $2"
}
has() { grep -qF -- "$2" "$fx/$1/out" || bad "$1" "the output lacks: $2"; }
getonly() { ! grep -v '^GET ' "$fx/$1/log" | grep -q . || bad "$1" "a request other than a GET was sent"; }
wtp() { printf '%s' "$repo/.claude/worktrees/$1"; }
q_pages="$q_plist
$q_p2"
states="$r_plist pulls-list-states.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
r_i388="GET $o/issues/388 200 issue-388-closed.json"
r_i408="GET $o/issues/408 200 issue-408.json"
r_i999="GET $o/issues/999 404 err-404.json"
c388="GET $o/issues/388/comments 200 comments-empty.json
POST $o/issues/388/comments 201 post-comment-201.json"
# prsha <fixture>: a copy of a captured PR list in the case's dir, each head.sha set to the local branch's tip (a PR's
# head.sha stays the branch's own tip through a server rebase); prints its path
prsha() {
    python3 -I - "$fxdir/$1" "$fx/$cur/$1" "$repo" <<'EOF'
import json, subprocess, sys

src, out, repo = sys.argv[1:]
prs = json.load(open(src))
for pr in prs:
    ref = "refs/heads/" + pr["head"]["label"]
    p = subprocess.run(["git", "-C", repo, "rev-parse", "--verify", "-q", ref], capture_output=True, text=True)
    if not p.returncode:
        pr["head"]["sha"] = p.stdout.strip()
json.dump(prs, open(out, "w"))
EOF
    printf '%s' "$fx/$cur/$1"
}
# jsonset <fixture> <python statement on d>: an edited copy of a fixture in the case's dir; prints its path
jsonset() {
    local out
    out=$(mktemp "$fx/$cur/json.XXXXXX")
    python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); exec(sys.argv[3]); json.dump(d, open(sys.argv[2], "w"))' \
        "$fxdir/$1" "$out" "$2"
    printf '%s' "$out"
}
use_states() { # the open, merged and closed list, at the case's branch tips
    states="$r_plist $(prsha pulls-list-states.json)
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
}
use_390() { # the merged PR of 390, at the case's branch tip
    r_390="$r_plist $(prsha pulls-list-390.json)
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
}
mk_prune() { # mk_prune <case>: merged, closed unmerged, open, and no-PR branches with a closed, an open and no issue
    mk "$1"
    mkbranch 431-mermaid-zoom-cache
    server_merge ff 431-mermaid-zoom-cache
    mkbranch $cb
    pushed $cb
    mkbranch 390-harness-log
    git -C "$repo" branch --no-track 388-paved-road origin/main
    git -C "$repo" branch --no-track 408-still-open origin/main
    git -C "$repo" branch --no-track 999-no-issue origin/main
    use_states
}
exists() { git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch $2 was removed"; }
absent() { ! git -C "$repo" rev-parse --verify -q "refs/heads/$2" >/dev/null || bad "$1" "the branch $2 is still there"; }

mk_prune prune-preview
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-preview 0 "1 to remove, 5 kept; to remove: devflow clean --prune --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune
getonly prune-preview
line prune-preview "keep  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged: needs --abandoned"
line prune-preview "keep  388-paved-road  -  no PR  no PR, issue closed: needs --abandoned"
line prune-preview "keep  390-harness-log  $(wtp 390-harness-log)  PR #390 open  open PR"
line prune-preview "keep  408-still-open  -  no PR  no PR, and its issue is open"
line prune-preview "would remove  431-mermaid-zoom-cache  $(wtp 431-mermaid-zoom-cache)  PR #433 merged  merged"
line prune-preview "keep  999-no-issue  -  no PR  no PR, and its issue can't be read as an issue"
for b in 431-mermaid-zoom-cache $cb 390-harness-log; do kept prune-preview "$b"; done
for b in 388-paved-road 408-still-open 999-no-issue; do exists prune-preview "$b"; done

mk_prune prune-yes
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-yes 0 "1 removed, 5 kept" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --yes
getonly prune-yes
gone prune-yes 431-mermaid-zoom-cache
for b in $cb 390-harness-log; do kept prune-yes "$b"; done
for b in 388-paved-road 408-still-open 999-no-issue; do exists prune-yes "$b"; done

mk_prune prune-abandoned-preview
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-abandoned-preview 0 "3 to remove, 3 kept; to remove: devflow clean --prune --abandoned --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned
getonly prune-abandoned-preview
line prune-abandoned-preview "would remove  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged"
line prune-abandoned-preview "would remove  388-paved-road  -  no PR  no PR, issue closed"
kept prune-abandoned-preview $cb
exists prune-abandoned-preview 388-paved-road

# --abandoned --yes: each abandoned branch gets its status line after the removal, a merged one none
mk_prune prune-abandoned-yes
ROUTES="$states
$r_i388
$r_i408
$r_i999
$c325_comment
$c388"
LOGHAS=('cleaned up: PR #335 closed unmerged' 'cleaned up: no PR')
t prune-abandoned-yes 0 "3 removed, 3 kept" "$q_pages
$q_c325
GET $o/issues/388
GET user
GET $o/issues/388/comments
GET $o/issues/388
POST $o/issues/388/comments
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned --yes
gone prune-abandoned-yes $cb
gone prune-abandoned-yes 431-mermaid-zoom-cache
absent prune-abandoned-yes 388-paved-road
kept prune-abandoned-yes 390-harness-log
exists prune-abandoned-yes 408-still-open
exists prune-abandoned-yes 999-no-issue

# merged branches that would lose work, or are in use, are kept: one case each, with --yes
q_keep="$q_pages"
keepcase() { # keepcase <case> <reason glob fragment>: run --prune --yes on the prepared case, which keeps 390
    ROUTES="$r_390"
    t "$1" 0 "0 removed, 1 kept" "$q_keep" -- clean --prune --yes
    has "$1" "$2"
}
mk390() { # mk390 <case>: a merged 390 branch with its worktree
    mk "$1"
    mkbranch 390-harness-log
    server_merge ff 390-harness-log
    use_390
}
mk390 prune-dirty
echo x >"$(wtp 390-harness-log)/notes.txt"
keepcase prune-dirty "would lose work: uncommitted or untracked: ?? notes.txt"
merged_kept prune-dirty
mk390 prune-uncommitted
echo more >>"$(wtp 390-harness-log)/change.txt"
keepcase prune-uncommitted "would lose work: uncommitted or untracked:  M change.txt"
merged_kept prune-uncommitted
mk390 prune-ignored
printf '.env\n' >"$repo/.git/info/exclude"
echo x >"$(wtp 390-harness-log)/.env"
keepcase prune-ignored "would lose work: ignored: .env"
merged_kept prune-ignored
mk390 prune-after-merge
echo later >"$(wtp 390-harness-log)/later.txt"
git -C "$(wtp 390-harness-log)" add later.txt
git -C "$(wtp 390-harness-log)" commit -q -m "feat(x): added after the merge"
ROUTES="$r_390
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-after-merge 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/390" -- clean --prune --yes
has prune-after-merge "would lose work: commit not on origin/main: "
has prune-after-merge "added after the merge"
merged_kept prune-after-merge
# git cherry skips merge commits, so one that is not on the target is looked for by itself
mk390 prune-merge-commit
git clone -q "$cbare" "$fx/$cur/other"
echo z >"$fx/$cur/other/z.txt"
git -C "$fx/$cur/other" add z.txt
git -C "$fx/$cur/other" commit -q -m "other: later on main"
git -C "$fx/$cur/other" push -q origin main
git -C "$repo" fetch -q origin
git -C "$(wtp 390-harness-log)" merge -q --no-ff --no-commit origin/main >/dev/null 2>&1
echo resolved >"$(wtp 390-harness-log)/only-in-the-merge.txt"
git -C "$(wtp 390-harness-log)" add only-in-the-merge.txt
git -C "$(wtp 390-harness-log)" commit -q -m "merge main with a change of its own"
ROUTES="$r_390
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-merge-commit 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/390" -- clean --prune --yes
has prune-merge-commit "would lose work: merge commit not on the target: "
merged_kept prune-merge-commit
mk prune-maincheckout
git -C "$repo" checkout -q -b 390-harness-log
use_390
keepcase prune-maincheckout "checked out in the main checkout"
exists prune-maincheckout 390-harness-log
mk390 prune-detached
git -C "$(wtp 390-harness-log)" checkout -q --detach
keepcase prune-detached "its worktree is on a detached HEAD"
merged_kept prune-detached
mk390 prune-locked
git -C "$repo" worktree lock --reason "in use" "$(wtp 390-harness-log)"
keepcase prune-locked "its worktree is locked"
merged_kept prune-locked
mk390 prune-locked-gone
git -C "$repo" worktree lock "$(wtp 390-harness-log)"
rm -rf "$(wtp 390-harness-log)"
keepcase prune-locked-gone "its worktree is locked"
exists prune-locked-gone 390-harness-log
mk390 prune-own-cwd
RUN_IN=$(wtp 390-harness-log)
keepcase prune-own-cwd "the command runs from its worktree"
merged_kept prune-own-cwd
mk390 prune-own-subdir
printf 'build/\n' >"$repo/.git/info/exclude"
mkdir -p "$(wtp 390-harness-log)/build/sub"
RUN_IN=$(wtp 390-harness-log)/build/sub
keepcase prune-own-subdir "the command runs from its worktree"
merged_kept prune-own-subdir
# a worktree dir deleted by hand is no reason to keep the branch
mk390 prune-gone-worktree
rm -rf "$(wtp 390-harness-log)"
ROUTES="$r_390"
t prune-gone-worktree 0 "1 removed, 0 kept" "$q_keep" -- clean --prune --yes
gone prune-gone-worktree 390-harness-log

# abandoned branches: a commit that is not on the remote branch keeps them, and with --remote one not on the target
mk prune-abandoned-unpushed
mkbranch $cb
use_states
ROUTES="$states"
t prune-abandoned-unpushed 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --abandoned --yes
has prune-abandoned-unpushed "would lose work: commit not on origin/$cb nor origin/main: "
kept prune-abandoned-unpushed $cb
mk prune-remote-unmerged
mkbranch $cb
pushed $cb
use_states
ROUTES="$states"
t prune-remote-unmerged 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --abandoned --remote --yes
has prune-remote-unmerged "would lose work: commit not on origin/main: "
kept prune-remote-unmerged $cb
git -C "$cbare" rev-parse --verify -q "refs/heads/$cb" >/dev/null || bad prune-remote-unmerged "the remote branch was deleted"

# --remote deletes origin/<branch> too, merged and abandoned
mk prune-remote
mkbranch 431-mermaid-zoom-cache
pushed 431-mermaid-zoom-cache
server_merge ff 431-mermaid-zoom-cache
mkbranch $cb
pushed $cb
server_merge ff $cb
use_states
ROUTES="$states
$c325_comment"
LOGHAS=('cleaned up: PR #335 closed unmerged, remote branch deleted')
t prune-remote 0 "2 removed, 0 kept" "$q_pages
$q_c325" -- clean --prune --abandoned --remote --yes
gone prune-remote $cb
gone prune-remote 431-mermaid-zoom-cache
for b in $cb 431-mermaid-zoom-cache; do
    ! git -C "$cbare" rev-parse --verify -q "refs/heads/$b" >/dev/null || bad prune-remote "origin still has $b"
done

# a failed removal and a failed check don't stop the other branches, and exit 1
mk_prune prune-failures
: >"$repo/.git/refs/heads/$cb.lock"
ROUTES="$states
GET $o/issues/388 500 err-500-merge.json
$r_i408
$r_i999"
t prune-failures 1 "1 removed, 3 kept, 2 failed" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned --yes
has prune-failures "failed  $cb  $(wtp $cb)  PR #335 closed unmerged  see the error above; its worktree is gone"
has prune-failures "failed  388-paved-road  -  no PR  see the error above"
exists prune-failures $cb
exists prune-failures 388-paved-road
gone prune-failures 431-mermaid-zoom-cache
# only the status write fails: the branch is gone and the output says so
mk prune-nostatus
mkbranch $cb
pushed $cb
use_states
ROUTES="$states
GET user 200 user.json
GET $o/issues/325/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 500 err-500-merge.json"
t prune-nostatus 1 "1 removed, 0 kept, 1 failed" "$q_pages
$q_c325" -- clean --prune --abandoned --yes
has prune-nostatus "removed  $cb  $(wtp $cb)  PR #335 closed unmerged  PR closed unmerged; the status line was NOT written"
gone prune-nostatus $cb

# a name used again: the old PR's head is not this branch's tip, so it decides nothing while the issue is open
r_i390="GET $o/issues/390 200 issue-390-merge-agent.json"
q_i390="$q_pages
GET $o/issues/390"
reused() { # reused <case>: a fresh `devflow start` worktree of 390, no commit yet
    mk "$1"
    mkbranch 390-harness-log 0
}
reused prune-reused
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_i390"
t prune-reused 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
has prune-reused "its issue is open and the branch is not the head of PR #390"
merged_kept prune-reused
for case in "prune-reused-nohead:del d[0]['head']['sha']" "prune-reused-badhead:d[0]['head']['sha'] = 'main'"; do
    reused "${case%%:*}"
    ROUTES="$r_plist $(jsonset pulls-list-390.json "${case#*:}")
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_i390"
    t "${case%%:*}" 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
    merged_kept "${case%%:*}"
done
reused prune-reused-noissue
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/390 404 err-404.json"
t prune-reused-noissue 0 "0 removed, 1 kept" "$q_i390" -- clean --prune --yes
has prune-reused-noissue "its issue can't be read as an issue and the branch is not the head of PR #390"
merged_kept prune-reused-noissue
reused prune-reused-closed
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/390 200 $(jsonset issue-390-merge-agent.json 'd["state"] = "closed"')"
t prune-reused-closed 0 "1 removed, 0 kept" "$q_i390" -- clean --prune --yes
gone prune-reused-closed 390-harness-log
mk prune-reused-abandoned
mkbranch $cb 0
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
GET $o/issues/325 200 $(jsonset issue-388.json 'd["number"] = 325')"
t prune-reused-abandoned 0 "0 removed, 1 kept" "$q_pages
GET $o/issues/325" -- clean --prune --abandoned --yes
has prune-reused-abandoned "its issue is open and the branch is not the head of PR #335"
kept prune-reused-abandoned $cb
# merged by a server rebase: head.sha is still the branch's tip, so no issue is read
mk prune-rebased
mkbranch 390-harness-log
server_merge rebase 390-harness-log
use_390
ROUTES="$r_390"
t prune-rebased 0 "1 removed, 0 kept" "$q_pages" -- clean --prune --yes
gone prune-rebased 390-harness-log

# a tag with the branch's name: the short name would resolve to the tag, and the branch's commit would go unchecked
tagged() { git -C "$repo" tag "$1" origin/main; } # tagged <branch>
mk prune-tag
mkbranch 390-harness-log
tagged 390-harness-log
use_390
ROUTES="$r_390"
t prune-tag 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
has prune-tag "would lose work: commit not on origin/main: "
merged_kept prune-tag
mk prune-tag-noworktree
mkbranch 390-harness-log
git -C "$repo" worktree remove "$(wtp 390-harness-log)"
tagged 390-harness-log
use_390
ROUTES="$r_390"
t prune-tag-noworktree 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
exists prune-tag-noworktree 390-harness-log
mk clean-tag
mkbranch $cb
tagged $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-tag 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_pages" -- clean 325
kept clean-tag $cb
mk clean-merged-tag
mkbranch 390-harness-log
server_merge ff 390-harness-log
echo later >"$(wtp 390-harness-log)/later.txt"
git -C "$(wtp 390-harness-log)" add later.txt
git -C "$(wtp 390-harness-log)" commit -q -m "feat(x): added after the merge"
tagged 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-tag 1 "devflow: merged as $H, but git cherry shows 1 patch(es) of 390-harness-log*nothing was removed" "$q_pages
$q_status_comment" -- clean 390
merged_kept clean-merged-tag

# removing one branch unregisters no other missing worktree (moved, or on a disk that isn't mounted)
away() { # away: a second worktree of the case's clone whose directory is elsewhere now
    git -C "$repo" worktree add -q --no-track -b keep-me "$fx/$cur/away" origin/main
    mv "$fx/$cur/away" "$fx/$cur/moved"
}
registered() { git -C "$repo" worktree list --porcelain | grep -qxF "worktree $fx/$1/away" || bad "$1" "the other worktree was unregistered"; }
mk390 prune-gone-others
away
rm -rf "$(wtp 390-harness-log)"
ROUTES="$r_390"
t prune-gone-others 0 "1 removed, 0 kept" "$q_pages" -- clean --prune --yes
gone prune-gone-others 390-harness-log
registered prune-gone-others
mk clean-gone-others
mkbranch $cb
pushed $cb
away
rm -rf "$(wtp $cb)"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
t clean-gone-others 0 "devflow: cleaned up: PR #335 closed unmerged" "$q_pages
$q_c325" -- clean 325
gone clean-gone-others $cb
registered clean-gone-others
mk clean-merged-nowt-others
mkbranch 390-harness-log
server_merge ff 390-harness-log
git -C "$repo" worktree remove "$(wtp 390-harness-log)"
away
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
t clean-merged-nowt-others 0 "$merged_sha" "$q_pages
$q_status_comment" -- clean 390
gone clean-merged-nowt-others 390-harness-log
registered clean-merged-nowt-others

# origin/<branch> moves between the check and the delete: the lease refuses, and the new commit stays
raceshim() { # raceshim <branch>: a git that moves origin's branch just before a push, as another session would
    local real
    real=$(command -v git)
    mkdir -p "$fx/$cur/bin"
    cat >"$fx/$cur/bin/git" <<EOF
#!/bin/sh
if [ "\$1" = push ]; then
    c=\$($real -C "$cbare" commit-tree -p "$1" -m moved "$1^{tree}") && $real -C "$cbare" update-ref "refs/heads/$1" "\$c"
fi
exec $real "\$@"
EOF
    chmod +x "$fx/$cur/bin/git"
    EXTRA_ENV=("PATH=$fx/$cur/bin:$fx/bin:$PATH")
}
moved_kept() { # moved_kept <case> <branch>: origin still has the branch, with the other session's commit
    [ "$(git -C "$cbare" log -1 --format=%s "refs/heads/$2" 2>/dev/null)" = moved ] || bad "$1" "origin's new commit was deleted"
}
mk prune-remote-race
mkbranch 431-mermaid-zoom-cache
pushed 431-mermaid-zoom-cache
server_merge ff 431-mermaid-zoom-cache
use_states
ROUTES="$states"
raceshim 431-mermaid-zoom-cache
t prune-remote-race 1 "1 removed, 0 kept, 1 failed" "$q_pages" -- clean --prune --remote --yes
has prune-remote-race "the remote branch was NOT deleted"
moved_kept prune-remote-race 431-mermaid-zoom-cache
mk clean-remote-race
mkbranch $cb
pushed $cb
server_merge ff $cb
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$c325_comment"
raceshim $cb
t clean-remote-race 1 "*failed to push*" "$q_pages" -- clean 325 --remote
moved_kept clean-remote-race $cb
mk clean-merged-remote-race
mkbranch 390-harness-log
git -C "$(wtp 390-harness-log)" push -q origin 390-harness-log
server_merge ff 390-harness-log
ROUTES="$r_plist pulls-list-390.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json
$r_status_comment"
raceshim 390-harness-log
t clean-merged-remote-race 1 "*failed to push*" "$q_pages
$q_status_comment" -- clean 390 --remote
moved_kept clean-merged-remote-race 390-harness-log

# a file name that is not UTF-8 is listed, not a crash
mk390 prune-nonutf8
echo x >"$(wtp 390-harness-log)/$(printf 'bad\377.txt')"
ROUTES="$r_390"
t prune-nonutf8 0 "0 removed, 1 kept" "$q_pages" -- clean --prune --yes
has prune-nonutf8 "would lose work: uncommitted or untracked: ?? bad .txt"
merged_kept prune-nonutf8
mk clean-nonutf8
mkbranch $cb
pushed $cb
echo x >"$(wtp $cb)/$(printf 'bad\377.txt')"
ROUTES="$r_plist pulls-list.json
GET $o/pulls?state=all&limit=50&page=2 200 pulls-empty.json"
t clean-nonutf8 1 "devflow: nothing was removed; \`--discard\` removes it anyway (agents: ask the user first)" "$q_pages" -- clean 325
has clean-nonutf8 "uncommitted or untracked: ?? bad .txt"
kept clean-nonutf8 $cb

# an error nobody foresaw (here a PR whose base is no object) fails its branch, and the next one is still processed
mk_prune prune-unexpected
python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); d[2]["base"] = "oops"; json.dump(d, open(sys.argv[1], "w"))' \
    "$fx/$cur/pulls-list-states.json"
ROUTES="$states
$r_i388
$r_i408
$r_i999"
t prune-unexpected 1 "2 to remove, 3 kept, 1 failed; to remove: devflow clean --prune --abandoned --yes" "$q_pages
GET $o/issues/388
GET $o/issues/408
GET $o/issues/999" -- clean --prune --abandoned
has prune-unexpected "devflow: $cb: AttributeError: "
has prune-unexpected "failed  $cb  "

mk prune-empty
ROUTES=""
t prune-empty 0 "0 to remove, 0 kept" "" -- clean --prune

# usage errors: exit 2 before any request
for case in "prune-issue:clean --prune 325" "prune-list:clean --prune --list" "prune-discard:clean --prune --discard"; do
    mk "${case%%:*}"
    ROUTES=""
    read -ra args <<<"${case#*:}"
    t "${case%%:*}" 2 "devflow: clean --prune takes no issue, --list or --discard" "" -- "${args[@]}"
done
for case in "prune-yes-alone:clean --yes 325" "prune-abandoned-alone:clean --abandoned" "prune-list-yes:clean --list --yes"; do
    mk "${case%%:*}"
    ROUTES=""
    read -ra args <<<"${case#*:}"
    t "${case%%:*}" 2 "devflow: --yes and --abandoned go with clean --prune" "" -- "${args[@]}"
done

# ---- the profile block: a fence's `## ` line is profile text, a heading with no key fails loud ----
# the team repo's shape: the heading, a fence whose first line repeats it, then the keys. `branch:` comes last and is
# refused by Ctx, so reaching it shows the keys after the repeated heading were read.
mk profile-fenced
printf '# f\n\n## Git profile\n\n```text\n## Git profile\ndefault-branch: develop\nmaintenance-branch: none\nmerge: fast-forward-only\nbranch: other\n```\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-fenced 1 "devflow: the profile's branch: is not <issue>-<slug>, which devflow assumes" "" -- start 388 paved-road

mk profile-empty
printf '# f\n\n## Git profile\n\n## Next\n\ndefault-branch: develop\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-empty 1 "devflow: $repo/CLAUDE.md: the '## Git profile' heading is there but no 'key: value' line was read from it" "" -- start 388 paved-road

mk profile-prose
printf '# f\n\n## Git profile\n\nWe use the usual flow.\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-prose 1 "devflow: $repo/CLAUDE.md: the '## Git profile' heading is there but no 'key: value' line was read from it" "" -- start 388 paved-road

# a fence left open would run the block to the end of the file, over later sections' `key: value` lines
mk profile-unclosed
printf '# f\n\n## Git profile\n\n```text\ndefault-branch: develop\n\n## Deploy\n\nbranch: release\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-unclosed 1 "devflow: $repo/CLAUDE.md: an unclosed fenced block, so devflow can't tell where the '## Git profile' block ends" "" -- start 388 paved-road

# the heading only inside a fence is no heading: defaults, and the later section's `branch:` stays out of the profile
mk profile-fenced-only
printf '# f\n\n```text\n## Git profile\ndefault-branch: develop\n```\n\n## Deploy\n\n```yaml\nbranch: release\n```\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-fenced-only 1 "*fake-tea: no fixture for GET $o/issues/388*" "$q_issue" -- start 388 paved-road

# no heading at all: every key at its default, so start goes on to the forge
mk profile-none
printf '# f\n\nno profile here\n' >"$repo/CLAUDE.md"
ROUTES=""
t profile-none 1 "*fake-tea: no fixture for GET $o/issues/388*" "$q_issue" -- start 388 paved-road

# ---- the fake tea itself fails loud ----
: >"$fx/fake-routes"
rc=0
out=$(FAKE_TEA_ROUTES="$fx/fake-routes" FAKE_TEA_LOG="$fx/fake-log" "$fx/bin/tea" api -i -X PATCH x/y -d '{}' 2>&1) || rc=$?
if [ "$rc" != 99 ] || [[ $out != *"no fixture for PATCH x/y"* ]] || [ "$(cat "$fx/fake-log")" != "PATCH x/y {}" ]; then
    bad fake-tea-unmapped "exit $rc, output: $out, log: $(cat "$fx/fake-log" 2>/dev/null)"
else
    echo "ok   fake-tea-unmapped"
fi
rc=0
FAKE_TEA_ROUTES="$fx/fake-routes" "$fx/bin/tea" api -X POST x -d 'not json' >/dev/null 2>&1 || rc=$?
if [ "$rc" != 98 ]; then bad fake-tea-body "exit $rc, expected 98 for a body that is not JSON"; else echo "ok   fake-tea-body"; fi

exit "$fail"
