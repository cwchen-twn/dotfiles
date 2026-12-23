#!/usr/bin/env bash
# devflow (home/dot_local/bin/executable_devflow) on a GitLab origin, against a fake `glab` and a real git fixture: the
# GitLab twin of check-devflow.sh, with its own build directory, so the two can run at the same time. The fake
# (scripts/fixtures/devflow/fake-glab) answers from fixture files copied from real captures (README there), logs every
# request, and fails loud on one it has no route for or that is not in the form devflow must use.
#   scripts/check-devflow-gitlab.sh [path to devflow]
# shellcheck disable=SC2016,SC2034 # the fragments hold literal backticks and $, and the harness reads the variables
set -euo pipefail

fxdir=$(cd "$(dirname "$0")" && pwd)/fixtures/devflow
fx=$PWD/build/devflow-gitlab-fixture
fake=$fxdir/fake-glab
fake_name=glab
fake_env=FAKE_GLAB
url=https://gitlab.example.com/group/sub/project.git
# shellcheck source=scripts/devflow-harness.sh
. "$(dirname "$0")/devflow-harness.sh"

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
