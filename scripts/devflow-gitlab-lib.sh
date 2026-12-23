# shellcheck shell=bash
# What the GitLab suites of devflow share (check-devflow-gitlab*.sh): the harness set up for a GitLab origin and the
# fake glab, the stand-ins derived from the captures, and the routes and requests the cases are written in. Each suite
# has a build directory of its own, named after it, so they can run at the same time.
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the suites read the variables
fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/devflow
fx=${0##*/}
fx=$PWD/build/${fx%.sh}-fixture
fake=$fxdir/fake-glab
fake_name=glab
fake_env=FAKE_GLAB
url=https://gitlab.example.com/group/sub/project.git
# shellcheck source=scripts/devflow-harness.sh
. "$(dirname "$0")/devflow-harness.sh"

P=projects/group%2Fsub%2Fproject
N="$P/issues/2/notes?sort=asc&order_by=created_at&per_page=100&page=1"
G=$fxdir/gitlab
v=$fx/vary
mkdir -p "$v"
vary() { # vary <name> <fixture> <python statements on d>: a stand-in derived from a capture (README, "GitLab stand-ins")
    python3 -I - "$G/$2" "$v/$1" "$3" <<'EOF'
import json
import sys

d = json.load(open(sys.argv[1]))
exec(sys.argv[3])
json.dump(d, open(sys.argv[2], "w"))
EOF
}
wrap() { # wrap <case> <shell line using "$glab">: a glab of the case's own around the fake
    mkdir -p "$fx/$1/bin"
    printf '#!/bin/sh\nglab="%s"\n%s\n' "$fx/bin/glab" "$2" >"$fx/$1/bin/glab"
    chmod +x "$fx/$1/bin/glab"
    EXTRA_ENV=("PATH=$fx/$1/bin:$fx/bin:$PATH")
}
profile() { # profile <key lines>: the case's Git profile
    printf '# f\n\n## Git profile\n\n```text\n%b\n```\n' "$1" >"$repo/CLAUDE.md"
}
body() { # body <text, escapes read>: the case's input file, $in
    printf '%b' "$1" >"$fx/$cur/in.md"
    in=$fx/$cur/in.md
}

r_user="GET user 200 user.json"
r_project="GET $P 200 project.json"
r_issue="GET $P/issues/2 200 issue-get.json"
r_notes="GET $N 200 notes-get.json"
r_nonotes="GET $N 200 notes-empty.json"
r_post="POST $P/issues/2/notes 201 note-post.json"
r_put="PUT $P/issues/2/notes/1006 200 note-put.json"
r_mr="GET $P/merge_requests/1 200 mr-get-fresh.json"
q_user="GET user"
q_project="GET $P"
q_issue="GET $P/issues/2"
q_notes="GET $N"
q_post="POST $P/issues/2/notes"
q_put="PUT $P/issues/2/notes/1006"
q_mr="GET $P/merge_requests/1"
web=https://gitlab.example.com/group/sub/project
urlnote="$web/-/work_items/2#note_1006"
wt_of() { echo "$repo/.claude/worktrees/2-first-change"; }

vary issue-closed.json issue-get.json 'd["state"] = "closed"'
vary project-archived.json project.json 'd["archived"] = True'
vary project-develop.json project.json 'd["default_branch"] = "develop"'
unnamed="devflow: the project's default branch is not main: add \`default-branch:"
maint='default-branch: main\nmaintenance-branch: release'

fast=(DEVFLOW_CI_INTERVAL=0 DEVFLOW_CI_POLLS=5 DEVFLOW_MERGE_INTERVAL=0 DEVFLOW_MERGE_POLLS=8)
sha_of() { python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["sha"])' "$1"; }
mr_routes() { # mr_routes <fixture...>: the answers of the plain GET of the MR, in order
    local f
    for f in "$@"; do echo "GET $P/merge_requests/1 200 $f"; done
}
times() { # times <n> <request>
    local i
    for ((i = 0; i < $1; i++)); do echo "$2"; done
}
q_pipes="GET $P/merge_requests/1/pipelines?per_page=100" # whether the head has a pipeline the MR doesn't show yet
says() {                                                 # says <case> <text>: its output holds the text
    grep -qF -- "$2" "$fx/$1/out" || bad "$1" "the output lacks '$2': $(cat "$fx/$1/out")"
}
has_branch() { git -C "$repo" rev-parse --verify --quiet refs/heads/2-first-change >/dev/null; }
kept() { # kept <case>: the worktree and the branch are still there
    if [ ! -d "$(wt_of)" ] || ! has_branch; then bad "$1" "the worktree or branch was removed"; fi
}
gone() { # gone <case>: neither is
    if [ -e "$(wt_of)" ] || has_branch; then bad "$1" "the worktree or branch is still there"; fi
}
