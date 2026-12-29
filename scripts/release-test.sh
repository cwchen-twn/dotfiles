#!/usr/bin/env bash
# scripts/release.sh on a fixture repo with a bare origin: the CI image can be tagged after a Renovate-only change and
# with no change at all (a rebuild for newer apt packages), a preview tags nothing, and an existing tag is refused.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unset "${!GIT_@}" # a hook's GIT_DIR would point the fixture's git at the real repo
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.invalid
git config --global init.defaultBranch main

git init -q --bare "$tmp/origin"
git init -q "$tmp/work"
cd "$tmp/work"
git remote add origin "$tmp/origin"
echo 'tags: vX.Y.Z' >CLAUDE.md
git add CLAUDE.md

fail=0
check() { # <description> <condition...>
    local what=$1
    shift
    "$@" && return 0
    echo "FAIL: $what" >&2
    cat "$tmp/out" >&2
    fail=1
}
commit() { # <subject>
    git commit -q --allow-empty -m "$1"
    git push -q origin main
}
release() { # <args...>: exit status in $rc, output in $tmp/out
    rc=0
    "$repo/scripts/release.sh" "$@" >"$tmp/out" 2>&1 || rc=$?
}
on_origin() { [[ -n "$(git ls-remote --tags origin "refs/tags/$1")" ]]; }
not_on_origin() { ! on_origin "$1"; }
says() { grep -qF -- "$1" "$tmp/out"; }

commit 'feat(infra): An image'
release 1.0.0 'First'
check "a preview succeeds" test "$rc" = 0
check "a preview tags nothing" not_on_origin v1.0.0
release 1.0.0 'First' yes
check "confirm=yes pushes the tag" on_origin v1.0.0

commit 'chore(deps): Monthly tool updates'
release 1.0.1 'New pins' yes
check "a Renovate-only change is tagged" on_origin v1.0.1
check "its commit is listed" says '- chore(deps): Monthly tool updates'

release 1.0.2 'Newer Ansible' yes
check "a rebuild without commits is tagged" on_origin v1.0.2
check "its message is the summary" test "$(git tag -l --format='%(contents)' v1.0.2)" = 'Newer Ansible'

release 1.0.3 '#475 rebuild' yes
check "a summary starting with # is kept" test "$(git tag -l --format='%(contents)' v1.0.3)" = '#475 rebuild'

printf '#!/bin/sh\nexit 1\n' >"$tmp/origin/hooks/pre-receive"
chmod +x "$tmp/origin/hooks/pre-receive"
release 1.0.4 'Rejected' yes
check "a rejected push fails" test "$rc" != 0
check "a rejected push leaves no local tag" test -z "$(git tag -l v1.0.4)"
rm "$tmp/origin/hooks/pre-receive"

release 1.0.2 'Again' yes
check "an existing tag is refused" test "$rc" != 0

[[ "$fail" = 0 ]] || exit 1
echo "release: ok"
