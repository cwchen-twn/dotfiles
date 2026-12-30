#!/usr/bin/env bash
# devflow (home/dot_local/bin/executable_devflow) against a fake `tea` and a real git fixture. The fake tea
# (scripts/fixtures/devflow/fake-tea) answers from fixture files copied from real captures (README there), logs every
# request, and fails loud on one it has no route for. The git fixture is a bare origin plus clones under the suite's
# build directory, whose origin URL is a Gitea one rewritten to the bare repo (insteadOf), so `start` runs git for
# real. Every case asserts the exit status, the last output line and the requests logged: a case that prints
# nothing fails. This suite has start, status, the text functions, ready, ci-wait, the profile block and the fake tea
# itself; merge, the body commands, clean and clean --prune have their own. All of them are `make test/devflow`.
#   scripts/check-devflow.sh [path to devflow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# shellcheck source=scripts/devflow-tea-lib.sh
. "$(dirname "$0")/devflow-tea-lib.sh"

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

# the pre-push gate refuses: its reason is on the hook's stdout, and git's own error comes last
mk ready-hook-refuses
mkbranch 388-paved-road
printf '#!/bin/sh\necho "FAIL the gate says why"\nexit 1\n' >"$repo/.git/hooks/pre-push"
chmod +x "$repo/.git/hooks/pre-push"
ROUTES=$r_issue
WANT_PREV="FAIL the gate says why"
t ready-hook-refuses 1 "devflow: git push -u failed: error: failed to push some refs to *" "$q_issue" -- ready 388 --body-file "$body"
! git -C "$cbare" rev-parse -q --verify refs/heads/388-paved-road >/dev/null || bad ready-hook-refuses "the branch was pushed"

mk ready-no-worktree
ROUTES=""
t ready-no-worktree 1 "devflow: expected one worktree .claude/worktrees/388-*, found 0" "" -- ready 388 --body-file "$body"

# ---- --target on start and ready (a maintenance-branch) ----
longlived() { # main and release, each one commit ahead of where they parted, and a profile naming both
    git -C "$repo" push -q origin "$(git -C "$repo" commit-tree -p origin/main -m 'fix(x): on release' 'origin/main^{tree}'):refs/heads/release"
    git -C "$repo" push -q origin "$(git -C "$repo" commit-tree -p origin/main -m 'feat(x): on main' 'origin/main^{tree}'):refs/heads/main"
    git -C "$repo" fetch -q origin
    printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: release\n```\n' >"$repo/CLAUDE.md"
}
wants="devflow: this repo has a maintenance-branch: give --target default (main) or --target maintenance (release)"
none="devflow: --target maintenance: the Git profile has no maintenance-branch"
wt=.claude/worktrees/388-paved-road

mk start-no-target
longlived
ROUTES=""
t start-no-target 2 "$wants" "" -- start 388 paved-road
mk start-no-maintenance
ROUTES=""
t start-no-maintenance 2 "$none" "" -- start 388 paved-road --target maintenance
mk start-same-branch
printf '# f\n\n## Git profile\n\n```text\ndefault-branch: main\nmaintenance-branch: main\n```\n' >"$repo/CLAUDE.md"
ROUTES=""
t start-same-branch 1 "devflow: maintenance-branch and default-branch are both main" "" -- start 388 paved-road --target default
for target in default:main maintenance:release; do
    name=start-target-${target%:*}
    mk "$name"
    longlived
    ROUTES="$r_issue
$r_user
$r_comments
$r_post"
    t "$name" 0 "$repo/$wt" "$q_issue
GET user
$q_comments
$q_post" -- start 388 paved-road --target "${target%:*}"
    [ "$(git -C "$repo/$wt" rev-parse HEAD)" = "$(git -C "$cbare" rev-parse "${target#*:}")" ] || bad "$name" "the worktree is not at origin/${target#*:}"
done

target_case() { # target_case <case> <branch to start the work from> [branch name]: one commit on it
    local b=${3:-388-paved-road}
    mk "$1"
    longlived
    git -C "$repo" worktree add -q --no-track -b "$b" "$repo/.claude/worktrees/$b" "origin/$2"
    echo x >"$repo/.claude/worktrees/$b/change.txt"
    git -C "$repo/.claude/worktrees/$b" add change.txt
    git -C "$repo/.claude/worktrees/$b" commit -q -m "feat(x): a change"
}
unpushed() { ! git -C "$cbare" rev-parse -q --verify "refs/heads/388-paved-road" >/dev/null || bad "$cur" "the branch was pushed"; }

target_case ready-no-target main
ROUTES=""
t ready-no-target 2 "$wants" "" -- ready 388 --body-file "$body"
unpushed
mk ready-no-maintenance
mkbranch 388-paved-road
ROUTES=""
t ready-no-maintenance 2 "$none" "" -- ready 388 --body-file "$body" --target maintenance
unpushed

for target in default:main maintenance:release; do
    name=ready-target-${target%:*}
    target_case "$name" "${target#*:}"
    ROUTES=$r_ready
    LOGHAS=("\"base\":\"${target#*:}\"" '"title":"WIP: feat(x): a change"')
    t "$name" 0 "407" "$q_ready" -- ready 388 --body-file "$body" --target "${target%:*}"
done

# a resume checks --target too: the worktree was started from the other branch
target_case start-resume-wrong-target main
ROUTES=$r_issue
t start-resume-wrong-target 1 "devflow: 388-paved-road carries 1 commit(s) of origin/main that origin/release lacks: check --target" "$q_issue" -- start 388 paved-road --target maintenance
target_case start-resume-target release
ROUTES="$r_issue
$r_user
$r_comments
$r_post"
LOGHAS=('worktree resumed at')
t start-resume-target 0 "$repo/$wt" "$q_issue
GET user
$q_comments
$q_post" -- start 388 paved-road --target maintenance

carries() { echo "devflow: 388-paved-road carries 1 commit(s) of origin/$1 that origin/$2 lacks: check --target"; }
target_case ready-wrong-default release
ROUTES=""
t ready-wrong-default 1 "$(carries release main)" "" -- ready 388 --body-file "$body" --target default
unpushed
target_case ready-wrong-maintenance main
ROUTES=""
t ready-wrong-maintenance 1 "$(carries main release)" "" -- ready 388 --body-file "$body" --target maintenance
unpushed

# a merge-back branch: from the default branch, the maintenance branch merged in, titled from that merge
target_case ready-merge-back main 388-merge-back
git -C "$repo/.claude/worktrees/388-merge-back" reset -q --hard origin/main
git -C "$repo/.claude/worktrees/388-merge-back" merge -q --no-ff -m "chore: merge release back" origin/release
ROUTES=$r_ready
LOGHAS=('"base":"main"' '"head":"388-merge-back"' '"title":"WIP: chore: merge release back"')
t ready-merge-back 0 "407" "$q_ready" -- ready 388 --body-file "$body" --target default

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
