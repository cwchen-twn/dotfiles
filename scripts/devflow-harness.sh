# shellcheck shell=bash
# The harness the devflow suites share (check-devflow.sh, check-devflow-gitlab.sh): a clean git environment, a bare origin that each case
# copies and clones, and `t`, which runs one devflow case against a fake forge CLI and asserts its exit status, last
# output line and logged requests. A suite runs under `set -euo pipefail` and sets these before sourcing it:
#   fx         its own build directory, removed and made again here (two suites then run in parallel)
#   fxdir      the directory of its fixtures
#   fake       the fake forge CLI, linked into $fx/bin as $fake_name (the program devflow calls)
#   fake_env   the prefix of the fake's variables, <fake_env>_ROUTES and <fake_env>_LOG
#   url        the origin URL of every clone
# The suite's first argument, if any, is the devflow to test. Its cases end with `exit "$fail"`.
# shellcheck disable=SC2016,SC2053 # the fixture files hold literal backticks and $, the expected last line is a glob
# shellcheck disable=SC2034 # what `t` leaves behind, and repo and cur, are read by the suite
: "${fx:?}" "${fxdir:?}" "${fake:?}" "${fake_name:?}" "${fake_env:?}" "${url:?}"
suite=${0##*/}
suite=${suite%.sh}

# A git hook exports GIT_DIR and friends, which would send the fixtures' git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org

script=${1:-home/dot_local/bin/executable_devflow}
[ -x "$script" ] || {
    echo "$suite: $script is not an executable file" >&2
    exit 1
}
script=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")
[ -x "$fake" ] || {
    echo "$suite: $fake is not an executable file" >&2
    exit 1
}

rm -rf "$fx"
mkdir -p "$fx/bin"
ln -s "$fake" "$fx/bin/$fake_name"
# mise trusts by path in the user's state: a shim that logs the call keeps the fixture away from it.
printf '#!/bin/sh\necho "$PWD $*" >>"%s/mise.log"\n' "$fx" >"$fx/bin/mise"
chmod +x "$fx/bin/mise"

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
server_merge() { # server_merge ff|rebase|other <branch>: what the forge does to the case's origin when it merges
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
    out=$(cd "${RUN_IN:-$repo}" && env PATH="$fx/bin:$PATH" "${fake_env}_ROUTES=$fx/$name/routes" "${fake_env}_LOG=$fx/$name/log" \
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
