#!/bin/bash
# The push-guard hook asks before a git push of a tag, the default or the maintenance branch, and when it cannot read
# the command. A fixture repo (profile with default-branch: develop and maintenance-branch: hotfix, a tag v1.0.0, an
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

t tag-name ask "git push origin v1.0.0"
t tag-ref ask "git push origin refs/tags/v1.0.0"
t tag-plus ask "git push origin +v1.0.0"
t tag-dst ask "git push origin x:v1.0.0"
t new-tag-dst ask "git push origin HEAD:refs/tags/v9.9.9"
t two-pushes ask "git push origin 234-push-guard; git push origin v1.0.0"
t quoted-git ask "'git' push origin v1.0.0"
t bash-c ask "bash -c 'git push origin v1.0.0'"
t heads-dst ask "git push origin HEAD:heads/develop"
t refs-other ask "git push origin HEAD:refs/remotes/origin/x"
t grep-mention none "grep -n 'git push' README.md"
t default ask "git push origin develop"
t default-ref ask "git push -u origin refs/heads/develop"
t maintenance ask "git push origin hotfix"
t head-dst ask "git push origin HEAD:develop"
t dash-c ask "git -C $fx/repo push origin develop"
t cmd-subst ask 'git push origin $(echo x)'
t backtick ask 'git push origin `echo x`'
t glob ask "git push origin 'refs/heads/*'"
t glob-bare ask "git push origin dev*"
t cd ask "cd /tmp && git push origin 234-push-guard"
t unpaired-quote ask "git push origin 'x"
t tags-flag ask "git push --tags origin"
t all-flag ask "git push --all origin"
t push-option ask "git push -o ci.skip origin 234-push-guard"
t rtk-tag ask "rtk git push origin v1.0.0"
t after-semicolon ask "echo hi; git push origin develop"
t issue-branch none "git push -u origin 234-push-guard"
t issue-branch-heads none "git push origin refs/heads/234-push-guard"
t issue-branch-plus none "git push --force-with-lease origin +234-push-guard"
t issue-branch-src-dst none "git push origin 234-push-guard:234-push-guard"
t issue-branch-head none "git push origin HEAD"
t issue-branch-rtk none "rtk git push -u origin 234-push-guard"
t issue-branch-mise none "mise exec -- git push -u origin 234-push-guard"
t issue-branch-dash-c none "git -C $fx/repo push origin 234-push-guard"
t no-refspec-issue-branch none "git push"
t no-push none "git status && git log --oneline"
t push-word-only none "git log --grep push"
t no-git none "echo push v1.0.0"

# The current branch is protected: a bare push and HEAD ask.
g checkout -q develop
t bare-on-default ask "git push"
t head-on-default ask "git push origin HEAD"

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
