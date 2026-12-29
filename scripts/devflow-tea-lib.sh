# shellcheck shell=bash
# What the tea suites of devflow share (check-devflow*.sh, not the GitLab ones): the harness set up for a Gitea origin
# and the fake tea, and the routes, requests and helpers that more than one suite is written in. Each suite has a build
# directory of its own, named after it, so they can run at the same time.
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the suites read the variables
fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/devflow
fx=${0##*/}
fx=$PWD/build/${fx%.sh}-fixture
fake=$fxdir/fake-tea
fake_name=tea
fake_env=FAKE_TEA
url=https://git.example.org/cwchen-twn/dotfiles.git
# shellcheck source=scripts/devflow-harness.sh
. "$(dirname "$0")/devflow-harness.sh"

o=repos/cwchen-twn/dotfiles
r_issue="GET $o/issues/388 200 issue-388.json"
r_user="GET user 200 user.json"
r_comments="GET $o/issues/388/comments 200 comments-empty.json"
r_post="POST $o/issues/388/comments 201 post-comment-201.json"
q_issue="GET $o/issues/388"
q_comments="GET $o/issues/388/comments"
q_post="POST $o/issues/388/comments"
url201=https://git.chenantunez.com/cwchen-twn/dotfiles/issues/388#issuecomment-8174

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

# -- clean: what its suite and clean --prune's share --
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
