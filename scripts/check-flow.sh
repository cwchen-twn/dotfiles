#!/usr/bin/env bash
# flow (home/dot_local/bin/executable_flow) against a fake `tea` and a real git fixture. The fake tea
# (scripts/fixtures/flow/fake-tea) answers from fixture files copied from real captures (README there), logs every
# request, and fails loud on one it has no route for. The git fixture is a bare origin plus clones under
# build/flow-fixture, whose origin URL is a Gitea one rewritten to the bare repo (insteadOf), so `start` runs git for
# real. Every case asserts the exit status, the last output line and the requests logged: a case that prints
# nothing fails.
#   scripts/check-flow.sh [path to flow]
# shellcheck disable=SC2016,SC2053 # the fragments hold literal backticks and $, and the expected last line is a glob
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org

script=${1:-home/dot_local/bin/executable_flow}
[ -x "$script" ] || {
    echo "check-flow: $script is not an executable file" >&2
    exit 1
}
script=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")
fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/flow
[ -x "$fxdir/fake-tea" ] || {
    echo "check-flow: $fxdir/fake-tea is not an executable file" >&2
    exit 1
}

fx=$PWD/build/flow-fixture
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
mk() { # mk <case> [origin url]: a clone whose origin URL is the forge's and whose fetches go to the bare repo
    repo=$fx/$1/dotfiles
    mkdir -p "$fx/$1"
    git clone -q "$bare" "$repo"
    git -C "$repo" remote set-url origin "${2:-$url}"
    git -C "$repo" config "url.$bare.insteadOf" "${2:-$url}"
    : >"$fx/$1/log"
}

fail=0
bad() {
    echo "FAIL $1: $2" >&2
    fail=1
}

# t <name> <want status> <want last line, a glob> <want requests, one "METHOD endpoint" per line> -- <flow args>
# Routes come from the ROUTES variable; LOGHAS lists fragments each request log must hold.
LOGHAS=()
t() {
    local name=$1 want=$2 last=$3 reqs=$4 out rc=0 got
    shift 5
    printf '%s\n' "${ROUTES:-}" >"$fx/$name/routes"
    out=$(cd "$repo" && env PATH="$fx/bin:$PATH" FAKE_TEA_ROUTES="$fx/$name/routes" FAKE_TEA_LOG="$fx/$name/log" \
        FLOW_TODAY=2026-12-15 python3 -I "$script" "$@" 2>&1) || rc=$?
    got=$(cut -d' ' -f1,2 "$fx/$name/log")
    if [ "$rc" != "$want" ]; then
        bad "$name" "exit $rc, expected $want: $out"
    elif [ -z "$out" ]; then
        bad "$name" "no output"
    elif [[ $(printf '%s\n' "$out" | tail -n 1) != $last ]]; then
        bad "$name" "last line '$(printf '%s\n' "$out" | tail -n 1)' does not match '$last'"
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
        [ "$ok" = 1 ] && echo "ok   $name"
    fi
    LOGHAS=()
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
t start-closed 1 "flow: issue 388 is closed, not open" "$q_issue" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-closed "a worktree was created"

mk start-404
ROUTES="GET $o/issues/388 404 err-404.json"
t start-404 1 "flow: GET $o/issues/388: HTTP 404: not found" "$q_issue" -- start 388 paved-road

mk start-409
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 409 err-409-content-version.json"
t start-409 1 "flow: PATCH $o/issues/388: HTTP 409: the issue is already changed" "$q_issue
PATCH $o/issues/388
$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-409 "a worktree was created"

mk start-no-status
ROUTES="GET $o/issues/388 - issue-388.json"
t start-no-status 1 "flow: GET $o/issues/388: no HTTP status line from tea -i*" "$q_issue" -- start 388 paved-road

mk start-unmapped
ROUTES=""
t start-unmapped 1 "*fake-tea: no fixture for GET $o/issues/388*" "$q_issue" -- start 388 paved-road

mk start-bad-slug
ROUTES=""
t start-bad-slug 2 "flow: slug 'Bad_Slug' fails the allowlist \[a-z0-9-\]" "" -- start 388 Bad_Slug

mk start-other-branch
mkdir -p "$repo/.claude/worktrees/388-paved-road"
ROUTES="$r_issue"
t start-other-branch 1 "flow: $repo/.claude/worktrees/388-paved-road exists but is not a worktree on branch 388-paved-road (it is on main)" "$q_issue" -- start 388 paved-road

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
t start-board-200 1 "flow: PATCH $o/issues/388: HTTP 200" "$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-board-200 "a worktree was created"

mk start-board-missing
ROUTES="GET $o/issues/388 200 issue-388-noboard.json
PATCH $o/issues/388 201 patch-issue-201-noboard.json"
t start-board-missing 1 "flow: issue 388: the board PATCH answered without project 2" "$q_issue
PATCH $o/issues/388" -- start 388 paved-road
[ ! -e "$repo/.claude/worktrees/388-paved-road" ] || bad start-board-missing "a worktree was created"

mk start-github https://github.com/someone/proj.git
t start-github 2 "flow: github.com is not Gitea: use forges.md" "" -- start 388 paved-road
mk status-gitlab git@gitlab.example.com:acme/sub.git
t status-gitlab 2 "flow: gitlab.example.com is not Gitea: use forges.md" "" -- status 388 "done"
mk start-selfhosted-gitlab https://gitlab.corp.example.org/acme/proj.git
t start-selfhosted-gitlab 2 "flow: gitlab.corp.example.org is not Gitea: use forges.md" "" -- start 388 paved-road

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
t status-check-range 1 "flow: --check 9: the status comment has 3 criteria" "GET user
$q_comments" -- status 388 --check 9 -- "done"

mk status-patch-404
ROUTES="$r_user
GET $o/issues/388/comments 200 comments-flow.json
PATCH $o/issues/comments/8069 404 err-404.json"
t status-patch-404 1 "flow: PATCH $o/issues/comments/8069: HTTP 404: not found" "GET user
$q_comments
PATCH $o/issues/comments/8069" -- status 388 "done"

mk status-no-line
ROUTES=""
t status-no-line 2 "*the following arguments are required: line" "" -- status 388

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
