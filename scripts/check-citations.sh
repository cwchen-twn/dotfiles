#!/bin/bash
# Expiry of the agent config's citations (#389): a rule outlives its subject when it keeps naming a file that is gone
# (#378 deleted a guard; a rule file and three bullets kept citing it). Every Markdown file under
# home/dot_config/agents/ and home/dot_claude/ (the agent definitions, CLAUDE.md) is scanned for repo paths that start
# with `home/` or `scripts/` (source paths of this repo; relative links and other repos' paths are out of scope).
# A path in the project being worked on rather than this repo is written with a leading `./` (`./scripts/release.sh`),
# and so is another named repo's as `owner/repo:path`; both are skipped. A path must exist under the root, as file or directory.
# A target path that starts `~/.claude/` or `~/.config/agents/` must be a target chezmoi manages from this repo's
# `home/` (the set comes from `chezmoi managed`, rendered with ci/chezmoi.toml, never a hand-kept map). A managed
# symlink such as `~/.claude/rules` is followed with `chezmoi cat`, so `~/.claude/rules/x.md` resolves to
# `~/.config/agents/rules/x.md`. Nothing is exempt under those two prefixes: a file a tool writes there (a
# settings.local.json) is cited by its managed sibling or not at all.
# A trailing `.,;:` and a `#anchor` are dropped. Another repo's path is written `owner/repo:path`, and is skipped. A token
# with `<`, `>`, `*`, `{`, `}`, `$` or `…` is a template or glob and is skipped.
# A citation of something deleted on purpose is pinned and marked: `path@<hash>` (7 to 40 hex digits, the last commit
# that had it) on a line that also holds the word `historical`, e.g. `scripts/old.sh@1a2b3c4 (historical)`.
# Usage: check-citations.sh [root] (default: the repo root). Fails loud: a grep or chezmoi error is a failure, not "no
# citations".
set -euo pipefail

root=${1:-.}
dir=$root/home/dot_config/agents
status=0
tilde='~'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

[ -d "$dir" ] || {
    echo "check-citations: $dir: missing" >&2
    exit 1
}

fail() {
    echo "check-citations: $*" >&2
    status=1
}

chz() {
    chezmoi --source "$root/home" --config "$root/ci/chezmoi.toml" --destination "$tmp/dest" \
        --persistent-state "$tmp/state.boltdb" "$@"
}

# The managed targets (relative to $HOME), and the managed symlinks among them
if ! chz managed >"$tmp/managed" 2>"$tmp/chezmoi.err"; then
    fail "chezmoi managed failed: $(cat "$tmp/chezmoi.err")"
    exit 1
fi
chz managed --include=symlinks >"$tmp/symlinks" 2>"$tmp/chezmoi.err" || {
    fail "chezmoi managed --include=symlinks failed: $(cat "$tmp/chezmoi.err")"
    exit 1
}

# managed <path relative to $HOME>: it is a managed target, or lies under a managed symlink whose target is managed
managed() {
    local p=${1%/} link rest dest
    for _ in 1 2 3 4 5; do
        grep -qxF -- "$p" "$tmp/managed" && return 0
        link=$p
        while [ "$link" != . ] && [ "$link" != "${link%/*}" ] && ! grep -qxF -- "$link" "$tmp/symlinks"; do
            link=${link%/*}
        done
        grep -qxF -- "$link" "$tmp/symlinks" || return 1
        rest=${p#"$link"}
        dest=$(chz cat "$tmp/dest/$link") || return 1
        p=${dest#"${HOME%/}"/}$rest
        p=${p%/}
    done
    return 1
}

# citations <file> <pattern>: <line>:<token> per match into $tmp/hits; grep's exit 1 is no match, 2 or more is an error
# (an unreadable file, an invalid pattern, a grep without -P). Runs in the main shell so that fail sets the status.
citations() {
    local rc=0
    grep -noP "$2" "$1" >"$tmp/hits" || rc=$?
    if [ "$rc" -gt 1 ]; then
        fail "$1: grep failed (exit $rc), file not checked"
        : >"$tmp/hits"
    fi
}

# report <file> <line> <path> <pin>: fail unless <pin> is a hash and the line says historical
report() {
    local f=$1 n=$2 path=$3 pin=$4
    if [[ $pin =~ ^[0-9a-f]{7,40}$ ]] && sed -n "${n}p" "$f" | grep -q 'historical'; then
        return 0
    fi
    fail "$f:$n: cites $path, which this repo doesn't have (delete it, write another repo's path as owner/repo:path, or pin it: path@<hash> and the word historical on the line)"
}

# normalise <token>: drop a template/glob token (status 1), an anchor and trailing punctuation; sets path and pin
normalise() {
    local token=$1
    case $token in *'<'* | *'>'* | *'*'* | *'{'* | *'}'* | *'$'* | *…*) return 1 ;; esac
    token=${token%%#*}
    token=${token%[.,;:]}
    path=${token%%@*}
    pin=
    [ "$path" != "$token" ] && pin=${token#*@}
    return 0
}

while IFS= read -r -d '' f; do
    # repo paths; a path preceded by `:` (`owner/repo:scripts/x`) or a path character is not matched
    citations "$f" '(?<![A-Za-z0-9_./~:@-])(home|scripts)/[A-Za-z0-9_./@#<>*{}$…-]*'
    while IFS=: read -r n token; do
        normalise "$token" || continue
        [ -e "$root/$path" ] || report "$f" "$n" "$path" "$pin"
    done <"$tmp/hits"
    # target paths under the two prefixes the repo deploys
    citations "$f" '(?<![A-Za-z0-9_./~:@-])~/\.(claude|config/agents)(/[A-Za-z0-9_./@#<>*{}$…-]*)?'
    while IFS=: read -r n token; do
        normalise "$token" || continue
        path=${path:2} # drop the ~/
        managed "$path" || report "$f" "$n" "$tilde/$path" "$pin"
    done <"$tmp/hits"
done < <(find "$dir" "$root/home/dot_claude" -name '*.md' -print0 2>/dev/null)

exit "$status"
