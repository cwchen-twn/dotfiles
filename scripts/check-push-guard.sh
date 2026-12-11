#!/bin/bash
# The push-guard hook lets only `git push [-u] origin <issue-branch>` through and asks on every other git push: a
# tag, main, master, the default or maintenance branch, or any other form.
# A fixture repo (profile with default-branch: develop and maintenance-branch: hotfix, a tag v1.0.0, an
# issue branch) is built under build/push-guard-fixture and each command form is fed to the hook as JSON. A case that
# cannot run (no jq, no hook) fails: an empty result never counts as "nothing to check" unless the case expects it.
#   scripts/check-push-guard.sh [path to push-guard hook]
# The single-quoted strings below hold literal $, backticks and markdown fences on purpose.
# shellcheck disable=SC2016
set -euo pipefail

# A git hook exports GIT_DIR and friends, which would send the fixture's git calls to the real repository.
while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^GIT_' || true)

hook=${1:-home/dot_claude/hooks/executable_push-guard.sh}
[ -x "$hook" ] || {
    echo "check-push-guard: $hook is not an executable file" >&2
    exit 1
}
command -v jq >/dev/null || {
    echo "check-push-guard: jq is missing" >&2
    exit 1
}
hook=$(cd "$(dirname "$hook")" && pwd)/$(basename "$hook")

fx=$PWD/build/push-guard-fixture
rm -rf "$fx"
mkdir -p "$fx/home" "$fx/repo"
# The user's global git config and hooks must not reach the fixture.
export HOME=$fx/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
g() { git -C "$fx/repo" -c core.hooksPath=/dev/null "$@"; }
g init -q -b develop
g config user.email fixture@example.org
g config user.name fixture
printf '# fixture\n\n## Git profile\n\n```text\ndefault-branch: develop\nmaintenance-branch: hotfix\n```\n' >"$fx/repo/CLAUDE.md"
g add CLAUDE.md
g commit -q -m init
g tag v1.0.0
g branch hotfix
g checkout -q -b 234-push-guard

fail=0
# t <name> <ask|none> <command>
t() {
    local name=$1 want=$2 cmd=$3 out rc=0 got
    out=$(jq -n --arg c "$cmd" --arg d "$fx/repo" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' | "$hook" 2>&1) || rc=$?
    if [ "$rc" != 0 ]; then
        echo "FAIL $name: hook exit $rc: $out" >&2
        fail=1
        return
    fi
    if [ -z "$out" ]; then
        got=none
    elif [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out" 2>/dev/null)" = ask ] \
        && [ -n "$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out")" ]; then
        got=ask
    else
        got="unreadable: $out"
    fi
    if [ "$got" != "$want" ]; then
        echo "FAIL $name: got $got, expected $want: $cmd" >&2
        fail=1
    else
        echo "ok   $name"
    fi
}

# The prescribed form, with each prefix: no output.
t issue-branch none "git push -u origin 234-push-guard"
t issue-branch-plain none "git push origin 234-push-guard"
t issue-branch-rtk none "rtk git push -u origin 234-push-guard"
t issue-branch-mise none "mise exec -- git push -u origin 234-push-guard"
# Not a push: no output.
t no-push none "git status && git log --oneline"
t push-word-only none "git log --grep push"
t grep-mention none "grep -n 'git push' README.md"
t no-git none "echo push v1.0.0"
# The prescribed form with a protected name: ask.
t tag-name ask "git push origin v1.0.0"
t default ask "git push origin develop"
t maintenance ask "git push origin hotfix"
t main ask "git push -u origin main"
t master ask "rtk git push origin master"
t head ask "git push origin HEAD"
t refs-heads ask "git push origin refs/heads/234-push-guard"
t heads-short ask "git push origin heads/develop"
# Any other form of git push: ask.
t bare ask "git push"
t bare-origin ask "git push origin"
t at ask "git push origin @"
t tag-ref ask "git push origin refs/tags/v1.0.0"
t tag-word ask "git push origin tag v9"
t new-tag-dst ask "git push origin HEAD:refs/tags/v9.9.9"
t plus ask "git push origin +234-push-guard"
t src-dst ask "git push origin 234-push-guard:develop"
t delete-colon ask "git push origin :v1.0.0"
t delete-flag ask "git push origin --delete v1.0.0"
t glued-force ask "git push origin 234-push-guard -qf"
t glued-delete ask "git push -u origin 234-push-guard -qd"
t abbrev-delete ask "git push origin 234-push-guard --del"
t abbrev-no-verify ask "git push origin 234-push-guard --no-verif"
t flag-after-u ask "git push -u origin -q"
t push-option ask "git push origin 234-push-guard -o merge_request.merge_when_pipeline_succeeds"
t wildcard ask "git push origin '*:*'"
t main-trailing ask "git push origin main -q"
t two-branches ask "git push origin 234-push-guard develop"
t quoted-main ask "git push origin 'main'"
t tags-flag ask "git push --tags origin"
t trailing-space ask "git push origin 234-push-guard "
t backslash-newline ask $'git push origin \\\nmain'
t two-pushes ask "git push origin 234-push-guard; git push origin v1.0.0"
t chained ask "git push -u origin 234-push-guard && git switch main"
t cd ask "cd /tmp && git push -u origin 234-push-guard"
t pushd ask "pushd /tmp && git push -u origin 234-push-guard"
t dash-c ask "git -C $fx/repo push origin 234-push-guard"
t dash-c-config ask "git -c k=v push origin 234-push-guard"
t namespace ask "git --namespace=x push origin 234-push-guard"
t quoted-git ask "'git' push origin v1.0.0"
t bash-c ask "bash -c 'git push origin v1.0.0'"
t cmd-subst ask 'git push origin $(echo x)'
t backtick ask 'git push origin `echo x`'
t other-remote ask "git push upstream 234-push-guard"
t backtick-push ask 'echo `git push origin main`'
t head-lower ask "git push origin head"
t main-upper ask "git push origin Main"
t default-upper ask "git push origin Develop"
t empty-segment none "git status && echo pushed"

# A configured push refspec may send the branch elsewhere: ask.
g config remote.origin.push 'refs/heads/*:refs/heads/develop'
t push-refspec ask "git push -u origin 234-push-guard"
g config --unset remote.origin.push
g config push.followTags true
t follow-tags-config ask "git push -u origin 234-push-guard"
g config --unset push.followTags

# No profile and no origin/HEAD: the default branch is unknown, so even an issue branch asks.
mkdir -p "$fx/bare"
git -C "$fx/bare" -c core.hooksPath=/dev/null init -q -b develop
rc=0
out=$(jq -n --arg d "$fx/bare" '{cwd: $d, tool_input: {command: "git push -u origin 234-push-guard"}}' | "$hook" 2>&1) || rc=$?
if [ "$rc" = 0 ] && [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out" 2>/dev/null)" = ask ]; then
    echo "ok   no-default-known"
else
    echo "FAIL no-default-known: expected ask: $rc $out" >&2
    fail=1
fi

# Failing git (not a repo) must ask, never pass silently.
rc=0
out=$(jq -n --arg c "git push origin x" '{cwd: "/nonexistent-dir", tool_input: {command: $c}}' | "$hook" 2>&1) || rc=$?
if [ "$rc" = 0 ] && [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out" 2>/dev/null)" = ask ]; then
    echo "ok   bad-cwd"
else
    echo "FAIL bad-cwd: expected ask: $rc $out" >&2
    fail=1
fi
# A hook input that is not JSON must ask too (the ERR trap).
rc=0
out=$(echo 'git push {' | "$hook" 2>/dev/null) || rc=$?
if [ "$rc" = 0 ] && [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out" 2>/dev/null)" = ask ]; then
    echo "ok   bad-input"
else
    echo "FAIL bad-input: expected ask: $rc $out" >&2
    fail=1
fi

[ $fail -eq 0 ] || exit 1
