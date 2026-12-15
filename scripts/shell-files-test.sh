#!/bin/bash
# shellcheck disable=SC2016 # the fixtures' $1 is meant literally
# shell-files.sh lists what `make shell/lint` checks. In a scratch repo it must list a tracked script and a new,
# untracked one (once each), and skip an ignored script, a deleted tracked one, a chezmoi template and a non-shell
# file. shellcheck over its list must then fail on the untracked script's finding.
set -euo pipefail

src=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

# Under the commit hook git exports GIT_DIR, GIT_INDEX_FILE and the like: left set, the scratch repo's init, add and
# commit would act on the caller's repository (init sets core.bare=true in its shared config). Drop them, and the
# user's config and hooks, so every git call below sees the scratch repo only.
# shellcheck disable=SC2046 # one variable name per word
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES=$tmp

cd "$tmp"
git init -q
git config core.hooksPath /dev/null
[ "$(git rev-parse --absolute-git-dir)" = "$(cd "$tmp" && pwd -P)/.git" ] || {
    echo "not ok  scratch git dir is not $tmp/.git" >&2
    exit 1
}
printf '#!/bin/bash\necho "$1"\n' >tracked.sh
printf '#!/bin/bash\necho "$1"\n' >deleted.sh
printf '#!/bin/bash\necho "$1"\n' >template.sh.tmpl
printf '# shellcheck shell=sh\necho "$1"\n' >profile
printf 'not a script\n' >notes.txt
printf 'ignored.sh\n' >.gitignore
git add -A
git -c user.name=t -c user.email=t@t commit -q --no-verify -m init
rm deleted.sh
printf '#!/bin/bash\necho $1\n' >untracked.sh # SC2086
printf '#!/bin/bash\necho $1\n' >ignored.sh
printf '#!/bin/sh\necho "$1"\n' >template2.sh.tmpl

got=$("$src/scripts/shell-files.sh" | sort)
want=$(printf '%s\n' profile tracked.sh untracked.sh)
if [ "$got" = "$want" ]; then
    echo "ok      lists tracked and untracked scripts, once each"
else
    echo "not ok  listed files differ: got [$(echo "$got" | tr '\n' ' ')], want [$(echo "$want" | tr '\n' ' ')]" >&2
    failures=$((failures + 1))
fi

# shellcheck disable=SC2046 # the list is word-split on purpose, as the Makefile does
if out=$(shellcheck $("$src/scripts/shell-files.sh") 2>&1); then
    echo "not ok  shellcheck over the list passed: the untracked script's finding was not linted" >&2
    failures=$((failures + 1))
elif ! grep -q 'In untracked.sh line' <<<"$out" || ! grep -q 'SC2086' <<<"$out"; then
    echo "not ok  shellcheck failed, but not on untracked.sh's SC2086: $out" >&2
    failures=$((failures + 1))
else
    echo "ok      shellcheck over the list fails on the untracked script's finding"
fi

[ "$failures" -eq 0 ] || exit 1
