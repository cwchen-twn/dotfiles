#!/usr/bin/env bash
# devflow (home/dot_local/bin/executable_devflow) on a GitLab origin, against a fake `glab` and a real git fixture: the
# GitLab twin of check-devflow.sh, with its own build directory, so the two can run at the same time. merge and clean
# have suites of their own beside it. The fake
# (scripts/fixtures/devflow/fake-glab) answers from fixture files copied from real captures (README there), logs every
# request, and fails loud on one it has no route for or that is not in the form devflow must use.
#   scripts/check-devflow-gitlab.sh [path to devflow]
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the harness reads the variables
set -euo pipefail

# shellcheck source=scripts/devflow-gitlab-lib.sh
. "$(dirname "$0")/devflow-gitlab-lib.sh"

# ---- the fake glab itself: the answer's shape is the real one's, and a wrong call fails loud ----
glab_case() { # glab_case <name> <want status> <want output, a glob> <stdin> <glab args...>
    local name=$1 want=$2 glob=$3 in=$4 out rc=0
    shift 4
    out=$(printf '%s' "$in" | FAKE_GLAB_ROUTES="$fx/fake-routes" FAKE_GLAB_LOG="$fx/fake-log" "$fx/bin/glab" "$@" 2>&1) || rc=$?
    # shellcheck disable=SC2053 # the expected output is a glob
    if [ "$rc" != "$want" ]; then
        bad "$name" "exit $rc, expected $want: $out"
    elif [[ $out != $glob ]]; then
        bad "$name" "the output does not match '$glob': $out"
    else
        echo "ok   $name"
    fi
}
host=(--hostname gitlab.example.com)
json=(-H 'Content-Type: application/json' --input -)
printf '%s\n' 'GET user 200 user.json' 'GET gone 404 issue-404.json' 'GET down x -' \
    'GET list 200 notes-p1.json 2' 'GET last 200 notes-empty.json' >"$fx/fake-routes"
: >"$fx/fake-log"
glab_case fake-glab-ok 0 $'HTTP/2.0 200 OK\nContent-Type: application/json\r\n*\r\n\r\n{*"username": "dev"*}' '' api -i "${host[@]}" user
glab_case fake-glab-404 1 $'HTTP/2.0 404 Not Found\n*{*"404 Not found"*}glab: 404 Not found (HTTP 404)' '' api -i "${host[@]}" gone
glab_case fake-glab-down 1 '*dial tcp: no such host.*' '' api -i "${host[@]}" down
glab_case fake-glab-next-page 0 $'*\r\nX-Next-Page: 2\r\n\r\n\[*' '' api -i "${host[@]}" list
glab_case fake-glab-last-page 0 $'*\r\nX-Next-Page: \r\n\r\n\[\]' '' api -i "${host[@]}" last
glab_case fake-glab-unmapped 99 '*no fixture for PUT x/y' '{"a": 1}' api -i "${host[@]}" -X PUT "${json[@]}" x/y
[ "$(tail -n 1 "$fx/fake-log")" = 'PUT x/y {"a":1}' ] || bad fake-glab-unmapped "the log is: $(cat "$fx/fake-log")"
glab_case fake-glab-not-json 98 '*the body is not JSON*' 'not json' api -i "${host[@]}" -X PUT "${json[@]}" x/y
glab_case fake-glab-argv-body 98 '*unknown option -f' '' api -i "${host[@]}" -X PUT -f a=b x/y
glab_case fake-glab-no-host 98 '*--hostname is None*' '' api -i user
glab_case fake-glab-other-host 98 '*--hostname is gitlab.com*' '' api -i --hostname gitlab.com user
glab_case fake-glab-no-status 98 '*no -i*' '' api "${host[@]}" user

# ---- devflow on a GitLab origin ----
# -- which forge an origin is --
mk gl-scp git@gitlab.example.com:group/sub/project.git
ROUTES="$r_user
$r_notes
$r_issue
$r_put"
t gl-scp 0 "$urlnote" "$q_user
$q_notes
$q_issue
$q_put" -- status 2 'done'

# a host that only holds `gitlab` somewhere, and a project right under its group
mk gl-selfhosted https://selfhosted-gitlab.example.com/group/project.git
t gl-selfhosted 1 "devflow: GET projects/group%2Fproject/merge_requests/1: * --hostname is selfhosted-gitlab.example.com, *" "" -- merge 1
mk gl-one-part https://gitlab.example.com/project.git
t gl-one-part 1 "devflow: the origin path 'project' is not <group>/<project>" "" -- status 2 x
mk gl-bad-part 'https://gitlab.example.com/group/a;b/project.git'
t gl-bad-part 1 "devflow: the origin path 'group/a;b/project' is not <group>/<project>" "" -- status 2 x

# -- start --
mk start-ok
ROUTES="$r_project
$r_issue
$r_user
$r_nonotes
$r_post"
LOGHAS=("worktree created at \`$(wt_of)\`" '<!-- flow:status -->' '- [ ] First' '- [ ] Second')
t start-ok 0 "$(wt_of)" "$q_project
$q_issue
$q_user
$q_notes
$q_post" -- start 2 first-change
[ "$(git -C "$(wt_of)" rev-parse --abbrev-ref HEAD)" = 2-first-change ] || bad start-ok "the worktree is not on 2-first-change"

mk start-resume
mkbranch 2-first-change 0
ROUTES="$r_project
$r_issue
$r_user
$r_notes
$r_put"
LOGHAS=('worktree resumed at')
t start-resume 0 "$(wt_of)" "$q_project
$q_issue
$q_user
$q_notes
$q_put" -- start 2 first-change

r_closed="GET $P/issues/2 200 $v/issue-closed.json"
closed="devflow: issue 2 is closed, not open"
mk start-closed
ROUTES="$r_project
$r_closed"
t start-closed 1 "$closed" "$q_project
$q_issue" -- start 2 first-change
[ ! -e "$(wt_of)" ] || bad start-closed "a worktree was created"

mk start-state
vary issue-weird.json issue-get.json 'd["state"] = "weird"'
ROUTES="$r_project
GET $P/issues/2 200 $v/issue-weird.json"
t start-state 1 "devflow: issue 2: unknown state 'weird'" "$q_project
$q_issue" -- start 2 first-change

mk start-404
ROUTES="$r_project
GET $P/issues/2 404 issue-404.json"
t start-404 1 "devflow: GET $P/issues/2: HTTP 404: 404 Not found" "$q_project
$q_issue" -- start 2 first-change

vary project-badbranch.json project.json 'd["default_branch"] = "a;b"'
mk start-archived
ROUTES="GET $P 200 $v/project-archived.json"
t start-archived 1 "devflow: group/sub/project is archived (or its answer doesn't say it isn't)" "$q_project" -- start 2 first-change

mk start-default-unnamed
profile 'maintenance-branch: none'
ROUTES="GET $P 200 $v/project-develop.json"
t start-default-unnamed 1 "$unnamed develop\` to the Git profile" "$q_project" -- start 2 first-change
mk start-default-bad
profile 'maintenance-branch: none'
ROUTES="GET $P 200 $v/project-badbranch.json"
t start-default-bad 1 "$unnamed <name>\` to the Git profile" "$q_project" -- start 2 first-change
mk start-default-main # no key, and the project's default is main: nothing to say
profile 'maintenance-branch: none'
ROUTES="$r_project
$r_closed"
t start-default-main 1 "$closed" "$q_project
$q_issue" -- start 2 first-change
mk start-default-named # the profile names it: the project's own default doesn't matter
ROUTES="GET $P 200 $v/project-develop.json
$r_closed"
t start-default-named 1 "$closed" "$q_project
$q_issue" -- start 2 first-change

# a title that would put a command on a line of the status comment: refused before the worktree
mk start-title-lines
vary issue-title.json issue-get.json 'd["title"] = "x\n/close now"'
ROUTES="$r_project
GET $P/issues/2 200 $v/issue-title.json
$r_user
$r_nonotes
$r_post"
LOGHAS=('**Status** (x /close now)')
t start-title-lines 0 "$(wt_of)" "$q_project
$q_issue
$q_user
$q_notes
$q_post" -- start 2 first-change

# a criterion that starts with a slash word is a list item in the comment, which runs nothing
mk start-slash-criterion
vary issue-slash.json issue-get.json 'd["description"] = d["description"].replace("First", "/health answers")'
ROUTES="$r_project
GET $P/issues/2 200 $v/issue-slash.json
$r_user
$r_nonotes
$r_post"
LOGHAS=('- [ ] /health answers')
t start-slash-criterion 0 "$(wt_of)" "$q_project
$q_issue
$q_user
$q_notes
$q_post" -- start 2 first-change

# -- --target --
longlived() { # main and release, each one commit ahead of where they parted, pushed and fetched
    git -C "$repo" push -q origin "$(git -C "$repo" commit-tree -p origin/main -m 'fix(x): on release' 'origin/main^{tree}'):refs/heads/release"
    git -C "$repo" push -q origin "$(git -C "$repo" commit-tree -p origin/main -m 'feat(x): on main' 'origin/main^{tree}'):refs/heads/main"
    git -C "$repo" fetch -q origin
    profile "$maint"
}
wants="devflow: this repo has a maintenance-branch: give --target default (main) or --target maintenance (release)"
none="devflow: --target maintenance: the Git profile has no maintenance-branch"

mk start-no-target
profile "$maint"
ROUTES=""
t start-no-target 2 "$wants" "" -- start 2 first-change
mk start-no-maintenance
ROUTES=""
t start-no-maintenance 2 "$none" "" -- start 2 first-change --target maintenance
mk start-bad-maintenance
profile 'default-branch: main\nmaintenance-branch: a;b'
t start-bad-maintenance 1 "devflow: maintenance-branch fails the allowlist" "" -- start 2 first-change --target default
for target in default:main maintenance:release; do
    name=start-target-${target%:*}
    mk "$name"
    longlived
    ROUTES="$r_project
$r_issue
$r_user
$r_nonotes
$r_post"
    t "$name" 0 "$(wt_of)" "$q_project
$q_issue
$q_user
$q_notes
$q_post" -- start 2 first-change --target "${target%:*}"
    [ "$(git -C "$(wt_of)" rev-parse HEAD)" = "$(git -C "$cbare" rev-parse "${target#*:}")" ] || bad "$name" "the worktree is not at origin/${target#*:}"
done

mk start-merge-back-maintenance
longlived
ROUTES=""
t start-merge-back-maintenance 1 "devflow: 2-merge-back is a merge-back branch, which goes into main: use --target default" "" -- start 2 merge-back --target maintenance

# -- the transport --
mk glab-down
ROUTES="GET $P x -"
t glab-down 1 "devflow: GET $P: no HTTP status line (glab exited 1: *dial tcp: no such host.)" "$q_project" -- start 2 first-change
mk glab-exit
ROUTES="$r_project"
wrap glab-exit '"$glab" "$@"; exit 1'
t glab-exit 1 "devflow: GET $P: HTTP 200, but glab exited 1: *" "$q_project" -- start 2 first-change

# -- status --
mk status-update
ROUTES="$r_user
$r_notes
$r_issue
$r_put"
LOGHAS=('- 2026-12-15: done' '- [x] First')
t status-update 0 "$urlnote" "$q_user
$q_notes
$q_issue
$q_put" -- status 2 --check 1 'done'

mk status-new
ROUTES="$r_user
$r_nonotes
$r_issue
$r_post"
LOGHAS=('- 2026-12-15: hello')
t status-new 0 "$urlnote" "$q_user
$q_notes
$q_issue
$q_post" -- status 2 hello

# a system note and another person's note are not the status comment, whatever their first line
for c in 'status-system-note:d[1]["system"] = True' 'status-other-note:d[1]["author"]["username"] = "someone"'; do
    name=${c%%:*}
    mk "$name"
    vary "$name.json" notes-get.json "${c#*:}"
    ROUTES="$r_user
GET $N 200 $v/$name.json
$r_issue
$r_post"
    t "$name" 0 "$urlnote" "$q_user
$q_notes
$q_issue
$q_post" -- status 2 hello
done

N2=${N%1}2
mk status-page2
vary notes-first.json notes-p1.json 'del d[1]'
ROUTES="$r_user
GET $N 200 $v/notes-first.json 2
GET $N2 200 notes-get.json
$r_issue
$r_put"
t status-page2 0 "$urlnote" "$q_user
$q_notes
GET $N2
$q_issue
$q_put" -- status 2 'done'

mk status-no-next-page
ROUTES="$r_user
$r_notes"
wrap status-no-next-page '"$glab" "$@" | sed "/^X-Next-Page:/d"'
t status-no-next-page 1 "devflow: issues/2/notes*: the list has no X-Next-Page header, so it can't be read as complete" "$q_user
$q_notes" -- status 2 'done'

mk status-endless
ROUTES="$r_user
GET $N 200 notes-empty.json 2
GET $N2 200 notes-empty.json 2"
reqs="$q_user
$q_notes"
for _ in $(seq 99); do reqs+="
GET $N2"; done
t status-endless 1 "devflow: issues/2/notes*: more than 100 pages: the list is not read as complete" "$reqs" -- status 2 'done'

mk status-quick
ROUTES="$r_user
$r_notes"
t status-quick 1 "devflow: the comment: GitLab would run line 10 as a quick action, even in a fence: write it inside a line" "$q_user
$q_notes" -- status 2 $'ok\n/close'

mk status-bad-user
vary user-bad.json user.json 'd["username"] = "a b"'
ROUTES="GET user 200 $v/user-bad.json"
t status-bad-user 1 "devflow: the current user's login fails the allowlist" "$q_user" -- status 2 'done'

mk status-bad-url
vary issue-elsewhere.json issue-get.json 'd["web_url"] = "https://elsewhere.example.org/x/-/work_items/2"'
ROUTES="$r_user
$r_notes
GET $P/issues/2 200 $v/issue-elsewhere.json"
t status-bad-url 1 "devflow: issue 2: its web_url is not a URL of gitlab.example.com" "$q_user
$q_notes
$q_issue" -- status 2 'done'

# -- --repo, and the projects devflow will write to --
mk repo-other-top
body '## Description\n\nx\n'
t repo-other-top 2 "devflow: other/project is not in origin's top-level group group" "" -- issue other/project --title t --body-file "$in"
mk repo-one-part
t repo-one-part 2 "devflow: 'project' is not <group>/<project> (letters, digits, . _ - only)" "" -- prs --repo project
mk repo-bad-part
t repo-bad-part 2 "devflow: 'group/a;b' is not <group>/<project> (letters, digits, . _ - only)" "" -- prs --repo 'group/a;b'

repo_case() { # repo_case <case> <status> <route fixture> <message>: `status --repo group/other` refused
    mk "$1"
    ROUTES="GET projects/group%2Fother $2 $3"
    t "$1" 2 "$4" "GET projects/group%2Fother" -- status --repo group/other 2 x
}
other='d["path_with_namespace"] = "group/other"'
vary other-archived.json project.json "$other; d['archived'] = True"
vary other-noissues.json project.json "$other; d['issues_enabled'] = False"
vary other-disabled.json project.json "$other; d['issues_access_level'] = 'disabled'"
vary other-host.json project.json "$other; d['web_url'] = 'https://elsewhere.example.org/group/other'"
repo_case repo-404 404 project-404.json "devflow: no project group/other on gitlab.example.com"
repo_case repo-moved 200 project.json "devflow: asked for group/other, the forge answered with 'group/sub/project'"
repo_case repo-archived 200 "$v/other-archived.json" "devflow: group/other is archived (or its answer doesn't say it isn't)"
repo_case repo-no-issues 200 "$v/other-noissues.json" "devflow: group/other has issues turned off"
repo_case repo-issues-disabled 200 "$v/other-disabled.json" "devflow: group/other has issues turned off"
repo_case repo-host 200 "$v/other-host.json" "devflow: group/other is on 'elsewhere.example.org', not on origin's host gitlab.example.com"

# -- issue --
text='## Description\n\ntext\n\n```\nrun /close\n```\n'
new_issue='{"assignee_ids":[1001],"description":"## Description\n\ntext\n\n```\nrun /close\n```\n","title":"feat: A test issue"}'
issue_case() { # issue_case <case> <status> <answer> <want status> <message>: `devflow issue` with that POST answer
    mk "$1"
    body "$text"
    ROUTES="$r_project
$r_user
POST $P/issues $2 $3"
    LOGHAS=("POST $P/issues $new_issue")
    t "$1" "$4" "$5" "$q_project
$q_user
POST $P/issues" -- issue group/sub/project --title 'feat: A test issue' --body-file "$in"
}
again="don't run \`devflow issue\` again"
vary issue-unassigned.json issue-post.json 'd["assignees"] = []'
vary issue-other-ref.json issue-post.json 'd["references"]["full"] = "group/sub/other#2"'
vary issue-no-iid.json issue-post.json 'del d["iid"]'
issue_case issue-ok 201 issue-post.json 0 2
issue_case issue-400 400 issue-post-400.json 1 "devflow: POST $P/issues: HTTP 400: title: can't be blank"
issue_case issue-unassigned 201 "$v/issue-unassigned.json" 1 "devflow: issue group/sub/project#2 was created, but the answer does not list dev as assignee: $again"
issue_case issue-other-ref 201 "$v/issue-other-ref.json" 1 "devflow: issue 2 was created, but the answer names the repo 'group/sub/other', not group/sub/project: check it, $again"
issue_case issue-no-iid 201 "$v/issue-no-iid.json" 1 "devflow: an issue may be created in group/sub/project, but the answer has no number: check the repo, $again"
mk issue-lost
body "$text"
ROUTES="$r_project
$r_user
POST $P/issues x -"
t issue-lost 1 "devflow: POST $P/issues: no HTTP status line *: an issue may be created in group/sub/project, check the repo before a rerun" "$q_project
$q_user
POST $P/issues" -- issue group/sub/project --title t --body-file "$in"
mk issue-quick
body '## Description\n\n/close\n'
ROUTES="$r_project
$r_user"
t issue-quick 1 "devflow: the issue body: GitLab would run line 3 as a quick action, *" "$q_project
$q_user" -- issue group/sub/project --title t --body-file "$in"

# -- ready --
ready_case() { # ready_case <case> <PR body>: a worktree with one commit, and that body
    mk "$1"
    mkbranch 2-first-change
    body "$2"
}
pr='Closes #2\n\n## What\n\nx\n\nMerge: agent (agreed in plan)\n'
pushed() { git -C "$cbare" rev-parse --verify --quiet refs/heads/2-first-change >/dev/null; }
q_mrs="POST $P/merge_requests"
ready_routes() { # ready_routes <status> <answer to the MR POST>
    printf '%s\n' "$r_project" "$r_issue" "$r_user" "$q_mrs $1 $2" "$r_nonotes" "$r_post"
}
ready_reqs="$q_project
$q_issue
$q_user
$q_mrs"
ready_case ready-ok "$pr"
ROUTES=$(ready_routes 201 mr-post.json)
LOGHAS=("$q_mrs {\"assignee_id\":1001,\"description\":\"Closes #2\\n\\n## What\\n\\nx\\n\\nMerge: agent (agreed in plan)\\n\",\"remove_source_branch\":true,\"source_branch\":\"2-first-change\",\"squash\":false,\"target_branch\":\"main\",\"title\":\"Draft: feat(x): a change\"}"
    "draft PR #1 opened: $web/-/merge_requests/1")
t ready-ok 0 1 "$ready_reqs
$q_notes
$q_post" -- ready 2 --body-file "$in"
pushed || bad ready-ok "the branch was not pushed"

ready_case ready-dup "$pr"
ROUTES=$(ready_routes 409 mr-post-dup.json)
t ready-dup 1 "devflow: $q_mrs: HTTP 409: Another open merge request already exists for this source branch: !1" "$ready_reqs" -- ready 2 --body-file "$in"

ready_case ready-no-number "$pr"
vary mr-no-iid.json mr-post.json 'del d["iid"]'
ROUTES=$(ready_routes 201 "$v/mr-no-iid.json")
t ready-no-number 1 "devflow: the PR was created but the answer has no usable number (None): look it up by hand" "$ready_reqs" -- ready 2 --body-file "$in"

ready_case ready-quick "$pr/merge\n"
ROUTES=""
t ready-quick 1 "devflow: $fx/ready-quick/in.md: GitLab would run line 8 as a quick action, *" "" -- ready 2 --body-file "$in"
! pushed || bad ready-quick "the branch was pushed"

ready_case ready-archived "$pr"
ROUTES="GET $P 200 $v/project-archived.json"
t ready-archived 1 "devflow: group/sub/project is archived*" "$q_project" -- ready 2 --body-file "$in"
! pushed || bad ready-archived "the branch was pushed"

ready_case ready-default-unnamed "$pr"
printf '# f\n' >"$repo/CLAUDE.md"
ROUTES="GET $P 200 $v/project-develop.json"
t ready-default-unnamed 1 "$unnamed develop*" "$q_project" -- ready 2 --body-file "$in"
! pushed || bad ready-default-unnamed "the branch was pushed"

target_case() { # target_case <case> <branch to start the work from> [branch name]: one commit on it
    local b=${3:-2-first-change}
    mk "$1"
    longlived
    git -C "$repo" worktree add -q --no-track -b "$b" "$repo/.claude/worktrees/$b" "origin/$2"
    echo x >"$repo/.claude/worktrees/$b/change.txt"
    git -C "$repo/.claude/worktrees/$b" add change.txt
    git -C "$repo/.claude/worktrees/$b" commit -q -m "feat(x): a change"
    body "$pr"
}
unpushed() { ! git -C "$cbare" rev-parse --verify --quiet "refs/heads/${1:-2-first-change}" >/dev/null || bad "$cur" "the branch was pushed"; }

target_case ready-no-target main
ROUTES=""
t ready-no-target 2 "$wants" "" -- ready 2 --body-file "$in"
unpushed
ready_case ready-no-maintenance "$pr"
ROUTES=""
t ready-no-maintenance 2 "$none" "" -- ready 2 --body-file "$in" --target maintenance
unpushed

for target in default:main maintenance:release; do
    name=ready-target-${target%:*}
    target_case "$name" "${target#*:}"
    ROUTES=$(ready_routes 201 mr-post.json)
    LOGHAS=("\"target_branch\":\"${target#*:}\",\"title\":\"Draft: feat(x): a change\"")
    t "$name" 0 1 "$ready_reqs
$q_notes
$q_post" -- ready 2 --body-file "$in" --target "${target%:*}"
done

carries() { echo "devflow: 2-first-change carries 1 commit(s) of origin/$1 that origin/$2 lacks: check --target"; }
target_case ready-wrong-default release
ROUTES=""
t ready-wrong-default 1 "$(carries release main)" "" -- ready 2 --body-file "$in" --target default
unpushed
target_case ready-wrong-maintenance main
ROUTES=""
t ready-wrong-maintenance 1 "$(carries main release)" "" -- ready 2 --body-file "$in" --target maintenance
unpushed

# the default branch has nothing the maintenance one lacks, so only the name tells
target_case ready-merge-back-maintenance release 2-merge-back
ROUTES=""
t ready-merge-back-maintenance 1 "devflow: 2-merge-back is a merge-back branch, which goes into main: use --target default" "" -- ready 2 --body-file "$in" --target maintenance
unpushed 2-merge-back

# a merge-back branch: from the default branch, the maintenance branch merged in, titled from that merge
target_case ready-merge-back main 2-merge-back
git -C "$repo/.claude/worktrees/2-merge-back" reset -q --hard origin/main
git -C "$repo/.claude/worktrees/2-merge-back" merge -q --no-ff -m "chore: merge release back" origin/release
ROUTES=$(ready_routes 201 mr-post.json)
LOGHAS=('"source_branch":"2-merge-back","squash":false,"target_branch":"main","title":"Draft: chore: merge release back"')
t ready-merge-back 0 1 "$ready_reqs
$q_notes
$q_post" -- ready 2 --body-file "$in" --target default

# -- body: an issue or MR --
q_edit="PUT $P/issues/2"
issue_url="$web/-/work_items/2"
body_issue() { # body_issue <case> <want status> <want last line> <routes> <requests> [input]
    mk "$1"
    body "${6:-## Description\\n\\nnew text\\n}"
    ROUTES=$4
    t "$1" "$2" "$3" "$5" -- body issue 2 --section '## Description' --from "$in"
}
LOGHAS=('"description":"## Description\n\nnew text\n\n## Plan')
body_issue body-issue 0 "$issue_url" "$r_issue
$q_edit 200 issue-put.json" "$q_issue
$q_issue
$q_edit"
body_issue body-issue-same 0 "$issue_url" "$r_issue" "$q_issue" '## Description\n\ntext\n'
vary issue-moved.json issue-get.json 'd["description"] += "\n- more"'
vary issue-moved-put.json issue-get.json 'd["description"] = d["description"].replace("\ntext\n", "\nnew text\n") + "\n- more"'
vary issue-moved2.json issue-get.json 'd["description"] += "\n- yet more"'
r_moved="GET $P/issues/2 200 $v/issue-moved.json"
LOGHAS=('- none\n- more"}')
body_issue body-issue-moved 0 "$issue_url" "$r_issue
$r_moved
$q_edit 200 $v/issue-moved-put.json" "$q_issue
$q_issue
$q_issue
$q_edit"
body_issue body-issue-moved-twice 1 "devflow: issue 2 changed while it was being edited: run it again" "$r_issue
$r_moved
GET $P/issues/2 200 $v/issue-moved2.json" "$q_issue
$q_issue
$q_issue"
body_issue body-issue-not-sent 1 "devflow: issue 2: the answer to the edit is not what was sent: check it" "$r_issue
$q_edit 200 issue-get.json" "$q_issue
$q_issue
$q_edit"
body_issue body-issue-quick 1 "devflow: the new text of issue 2: GitLab would run line 3 as a quick action, *" "$r_issue" "$q_issue
$q_issue" '## Description\n\n/close\n'

mk body-pr
body '## What\n\nnew\n'
vary mr-edited.json mr-get-fresh.json 'd["description"] = d["description"].replace("\nx\n", "\nnew\n")'
ROUTES="$r_mr
PUT $P/merge_requests/1 200 $v/mr-edited.json"
LOGHAS=("PUT $P/merge_requests/1 {\"description\":")
t body-pr 0 "$web/-/merge_requests/1" "$q_mr
$q_mr
PUT $P/merge_requests/1" -- body pr 1 --section '## What' --from "$in"

# -- body: a note --
note=$P/issues/2/notes/1006
mrnote=$P/merge_requests/1/notes/1010
note_case() { # note_case <case> <want status> <want last line> <routes> <requests> [input]
    mk "$1"
    body "${6:-## Notes\\n\\nbye\\n}"
    ROUTES=$4
    t "$1" "$2" "$3" "$5" -- body issue 2 --comment 1006 --section '## Notes' --from "$in"
}
note_reqs="$q_user
GET $note
$q_issue"
LOGHAS=("PUT $note {\"body\":" '## Notes\n\nbye')
note_case note-ok 0 "$urlnote" "$r_user
GET $note 200 note-get.json
$r_issue
PUT $note 200 note-put.json" "$note_reqs
GET $note
PUT $note"
vary note-same.json note-get.json 'd["body"] = "## Notes\n\nbye"'
note_case note-same 0 "$urlnote" "$r_user
GET $note 200 $v/note-same.json
$r_issue" "$note_reqs"
vary note-changed.json note-get.json 'd["body"] += "\n- more"'
note_case note-changed 1 "devflow: comment 1006 changed while it was being edited: run it again" "$r_user
GET $note 200 note-get.json
GET $note 200 $v/note-changed.json
$r_issue" "$note_reqs
GET $note"
note_refused() { # note_refused <case> <change to the note> <message>
    vary "$1.json" note-get.json "$2"
    note_case "$1" 1 "$3" "$r_user
GET $note 200 $v/$1.json
$r_issue" "$note_reqs"
}
not_here="devflow: comment 1006 does not belong to issue 2"
note_refused note-other-user 'd["author"]["username"] = "someone"' "devflow: comment 1006 was not written by dev"
note_refused note-system 'd["system"] = True' "$not_here"
note_refused note-elsewhere 'd["noteable_iid"] = 3' "$not_here"
note_refused note-of-an-mr 'd["noteable_type"] = "MergeRequest"' "$not_here"
note_case note-404 1 "devflow: GET $note: HTTP 404: 404 Not found" "$r_user
GET $note 404 note-404.json" "$q_user
GET $note"
note_case note-quick 1 "devflow: the comment: GitLab would run line * as a quick action, *" "$r_user
GET $note 200 note-get.json
$r_issue" "$note_reqs
GET $note" '## Notes\n\n/close\n'

mk note-mr
body '## Notes\n\nbye\n'
ROUTES="$r_user
GET $mrnote 200 mr-note-post.json
$r_mr
PUT $mrnote 200 mr-note-post.json"
t note-mr 0 "$web/-/merge_requests/1#note_1010" "$q_user
GET $mrnote
$q_mr
GET $mrnote
PUT $mrnote" -- body pr 1 --comment 1010 --section '## Notes' --from "$in"

# -- prs --
list() { echo "GET $P/merge_requests?state=$1&order_by=created_at&sort=desc&per_page=50&page=$2"; }
outis() { # outis <case> <expected output>
    [ "$(cat "$fx/$1/out")" = "$2" ] || bad "$1" "the output is: $(cat "$fx/$1/out")"
}
prs_case() { # prs_case <case> <server state> <fixture> <want last line> [devflow prs args...]
    local name=$1 state=$2 fixture=$3 last=$4
    shift 4
    mk "$name"
    ROUTES="$(list "$state" 1) 200 $fixture"
    t "$name" 0 "$last" "$(list "$state" 1)" -- prs "$@"
}
l3=$'#3\topen\t2-second-change\tDraft: feat: 2-second-change'
l2=$'#2\tclosed unmerged\t2-third-change\tDraft: feat: 2-third-change'
l1=$'#1\topen\t2-first-change\tDraft: feat: 2-first-change'
prs_case prs-all all mr-list.json "$l1"
outis prs-all "$l3"$'\n'"$l2"$'\n'"$l1"
prs_case prs-open opened mr-list-src.json "$l1" --state open
prs_case prs-unmerged all mr-list.json "$l2" --state unmerged
vary mr-list-merged.json mr-list.json 'd[0]["state"] = "merged"'
prs_case prs-merged all "$v/mr-list-merged.json" $'#3\tmerged\t*' --state merged
prs_case prs-closed all "$v/mr-list-merged.json" "$l2" --state closed
outis prs-closed $'#3\tmerged\t2-second-change\tDraft: feat: 2-second-change\n'"$l2"
vary mr-list-fork.json mr-list-src.json 'd[0]["source_project_id"] = 1099'
prs_case prs-fork all "$v/mr-list-fork.json" $'#1\topen\tfork:2-first-change\t*'
vary mr-list-locked.json mr-list-src.json 'd[0]["state"] = "locked"'
prs_case prs-locked all "$v/mr-list-locked.json" "$l1"
mk prs-state
vary mr-list-weird.json mr-list-src.json 'd[0]["state"] = "weird"'
ROUTES="$(list all 1) 200 $v/mr-list-weird.json"
t prs-state 1 "devflow: MR 1: unknown state 'weird'" "$(list all 1)" -- prs

mk prs-pages
ROUTES="$(list all 1) 200 mr-list.json 2
$(list all 2) 200 mr-list-src.json"
t prs-pages 0 "$l1" "$(list all 1)
$(list all 2)" -- prs
[ "$(wc -l <"$fx/prs-pages/out")" = 4 ] || bad prs-pages "not the 4 lines of both pages"
mk prs-limit
ROUTES="$(list all 1) 200 mr-list.json 2"
t prs-limit 0 "$l3" "$(list all 1)" -- prs --limit 1

mk prs-repo # reads MRs only: a project with issues off is fine, and the path is matched whatever its case
vary project-noissues.json project.json 'd["issues_enabled"] = False'
ROUTES="GET projects/Group%2FSub%2FProject 200 $v/project-noissues.json
GET projects/Group%2FSub%2FProject/merge_requests?state=all&order_by=created_at&sort=desc&per_page=50&page=1 200 mr-list-src.json"
t prs-repo 0 "$l1" "GET projects/Group%2FSub%2FProject
GET projects/Group%2FSub%2FProject/merge_requests?state=all&order_by=created_at&sort=desc&per_page=50&page=1" -- prs --repo Group/Sub/Project

# -- lessons --
mk lessons-list
ROUTES="$r_mr"
t lessons-list 0 '\[{"n": 1, "text": "one"}, {"n": 2, "text": "two"}\]' "$q_mr" -- lessons 1
mk lessons-filed
vary mr-filed.json mr-get-fresh.json 'd["description"] += "\n\nFiled: group/sub/project#3"'
ROUTES="$r_mr
PUT $P/merge_requests/1 200 $v/mr-filed.json"
LOGHAS=('Filed: group/sub/project#3')
t lessons-filed 0 "Filed: group/sub/project#3" "$q_mr
$q_mr
PUT $P/merge_requests/1" -- lessons 1 --filed group/sub/project#3
mk lessons-404
ROUTES="GET $P/merge_requests/1 404 mr-404.json"
t lessons-404 1 "devflow: GET $P/merge_requests/1: HTTP 404: *" "$q_mr" -- lessons 1

# -- ci-wait --
ci_case() { # ci_case <case> <want status> <word> <reads of the MR> <fixture...>: the first one is read for the head
    # PIPES: the answer of the MR's list of pipelines, asked from the third read on that shows none for the head
    local name=$1 want=$2 word=$3 reads=$4 first=$5 sha reqs i
    shift 4
    mk "$name"
    case $first in /*) sha=$(sha_of "$first") ;; *) sha=$(sha_of "$G/$first") ;; esac
    ROUTES=$(mr_routes "$@")
    reqs=$(times "$reads" "$q_mr")
    if [ -n "${PIPES:-}" ]; then
        ROUTES+=$'\n'"$q_pipes 200 $PIPES"
        reqs=$(times 4 "$q_mr")
        for ((i = 4; i <= reads; i++)); do
            [ "$i" = 4 ] || reqs+=$'\n'$q_mr
            reqs+=$'\n'$q_pipes
        done
    fi
    EXTRA_ENV=("${fast[@]}" "DEVFLOW_CI_POLLS=${POLLS:-5}")
    [ "$want" != 0 ] || WANT_PREV=$sha
    t "$name" "$want" "$word" "$reqs" -- ci-wait 1
}
ci_case ci-success 0 success 2 mr-ci-success.json
ci_case ci-failed 0 failure 2 mr-ci-failed.json
ci_case ci-canceled 0 failure 4 mr-ci-running.json mr-ci-running.json mr-ci-canceling.json mr-ci-canceled.json
ci_case ci-skipped 0 no-ci 2 mr-ci-skipped.json
ci_case ci-optional 0 no-ci 2 mr-ci-optional.json
PIPES=pipelines-none.json
ci_case ci-none 0 no-ci 4 mr-ci-none.json
PIPES=pipelines-filtered.json
POLLS=12
ci_case ci-filtered 0 no-ci 11 mr-ci-filtered.json # the push made no pipeline: GitLab shows the one before for good
POLLS=9                                            # the MR had pipelines, so the head's may only be late: no no-ci before the tenth read
ci_case ci-filtered-early 0 timeout 10 mr-ci-filtered.json
POLLS=
vary pipelines-head.json pipelines-filtered.json "d[0]['sha'] = '$(sha_of "$G/mr-ci-filtered.json")'"
PIPES=$v/pipelines-head.json # it has one, which the MR doesn't show yet
ci_case ci-not-shown 0 timeout 6 mr-ci-filtered.json
PIPES=user.json
ci_case ci-pipes-shape 1 error 4 mr-ci-none.json
says ci-pipes-shape "devflow: PR 1: the answer is not a list of its pipelines"
for s in merge train; do # a merged result's pipeline that the MR doesn't show yet: running, so not no-ci
    vary "pipelines-$s.json" pipelines-filtered.json "d[:] = d[:1]; d[0]['ref'] = 'refs/merge-requests/1/$s'"
    PIPES=$v/pipelines-$s.json
    ci_case "ci-result-hidden-$s" 1 error 4 mr-ci-none.json
    says "ci-result-hidden-$s" "devflow: PR 1: its pipeline ran on a merged result, not on its head: the user reads CI and merges"
done
PIPES=
ci_case ci-timeout 0 timeout 6 mr-ci-running.json
ci_case ci-manual 1 error 2 mr-ci-manual.json
says ci-manual "devflow: PR 1: pipeline 1020 is blocked on a manual job: run it, then wait again"

# every other state GitLab documents is still pending
for s in created waiting_for_resource waiting_for_callback preparing pending scheduled; do
    vary "mr-ci-$s.json" mr-ci-success.json "d['head_pipeline']['status'] = '$s'"
    ci_case "ci-$s" 0 success 3 mr-ci-success.json "$v/mr-ci-$s.json" mr-ci-success.json
done
vary mr-ci-weird.json mr-ci-success.json 'd["head_pipeline"]["status"] = "weird"'
ci_case ci-weird 1 error 2 "$v/mr-ci-weird.json"
says ci-weird "devflow: PR 1: unknown pipeline status 'weird'"
vary mr-ci-nofield.json mr-ci-success.json 'del d["head_pipeline"]'
ci_case ci-nofield 1 error 2 "$v/mr-ci-nofield.json"

# the pipeline of another commit: never the head's, passed or not
for s in success failed skipped manual; do
    vary "mr-ci-other-$s.json" "mr-ci-$s.json" 'd["head_pipeline"]["sha"] = "0" * 40'
    PIPES=$v/pipelines-$s-head.json
    vary "pipelines-$s-head.json" pipelines-filtered.json "d[0]['sha'] = '$(sha_of "$v/mr-ci-other-$s.json")'"
    ci_case "ci-other-$s" 0 timeout 6 "$v/mr-ci-other-$s.json"
    PIPES=
done
for s in merge train; do # a merged results pipeline: green or not, it says nothing of the head
    vary "mr-ci-result-$s.json" mr-ci-success.json "d['head_pipeline'].update(sha='0' * 40, ref='refs/merge-requests/1/$s')"
    ci_case "ci-result-$s" 1 error 2 "$v/mr-ci-result-$s.json"
    says "ci-result-$s" "devflow: PR 1: its pipeline ran on a merged result, not on its head: the user reads CI and merges"
done
vary mr-ci-earlier.json mr-ci-success.json 'd["head_pipeline"].update(sha="0" * 40, status="failed")'
ci_case ci-other-then-own 0 success 3 mr-ci-success.json "$v/mr-ci-earlier.json" mr-ci-success.json
vary mr-ci-nopipe.json mr-ci-success.json 'd["head_pipeline"] = None'
ci_case ci-late 0 success 4 mr-ci-success.json "$v/mr-ci-nopipe.json" "$v/mr-ci-nopipe.json" mr-ci-success.json
ci_case ci-head-moved 1 error 2 mr-moved.json mr-moved-ready.json
says ci-head-moved "devflow: PR 1: its head is no longer $(sha_of "$G/mr-moved.json"): run it again for the new one"
mk ci-down
ROUTES="$(mr_routes mr-ci-success.json)
GET $P/merge_requests/1 x -"
EXTRA_ENV=("${fast[@]}")
t ci-down 1 error "$(times 2 "$q_mr")" -- ci-wait 1

# ---- the fixtures name no real group, project, person or host ----
if LC_ALL=C command grep -rnE '"(path_with_namespace|full_path|username|name|web_url|full)": ' "$fxdir/gitlab" \
    | command grep -vE '": "(group/sub(/project)?([#!][0-9]+)?|dev|Dev|sub|project|https://gitlab\.example\.com/[^"]*)",?$' >"$fx/names"; then
    bad fixture-names "a fixture holds a name that is not a placeholder: $(head -n 3 "$fx/names")"
elif LC_ALL=C command grep -rnE 'https?://' "$fxdir/gitlab" | command grep -v 'https://gitlab\.example\.com/' >"$fx/names"; then
    bad fixture-names "a fixture holds another host: $(head -n 3 "$fx/names")"
else
    echo "ok   fixture-names"
fi

exit "$fail"
