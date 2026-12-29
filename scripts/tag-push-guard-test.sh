#!/usr/bin/env bash
# The tag guard (home/dot_config/git/executable_tag-push-guard.sh) through real pushes into throwaway bare repos,
# configured by the rendered global git config, beside a repo pre-push hook and without one. Where git
# is too old to run config hooks (CI's Debian), it installs the pin of mise.git.toml into a cache; it never skips
# (make test/tag-push-guard).
set -euo pipefail

# A git hook exports GIT_DIR, GIT_EXEC_PATH and friends, which would send these calls to the real repository.
unset "${!GIT_@}"
# the session's own variables: each case sets what it means
unset CLAUDECODE AI_AGENT AGENT_TAG_PUSH

repo=$(cd "$(dirname "$0")/.." && pwd)
die() {
    echo "tag-push-guard-test: $*" >&2
    exit 1
}
# sets $version; succeeds when that git runs the hooks of the config
runs_config_hooks() {
    version=$(git --version | awk '{ print $3 }')
    [[ $version =~ ^([0-9]+)\.([0-9]+) ]] || die "cannot read the git version '$version'"
    ((BASH_REMATCH[1] > 2 || (BASH_REMATCH[1] == 2 && BASH_REMATCH[2] >= 54)))
}
if ! runs_config_hooks; then
    pin=$(sed -n 's/^"conda:git" = "\([^"]*\)"$/\1/p' "$repo/mise.git.toml")
    [ -n "$pin" ] || die 'no "conda:git" = "<version>" line in mise.git.toml'
    # --shared, so it gets no shim: that would put it on every shell's PATH
    cache=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-git/$pin
    bin=$cache/conda-git/$pin/bin
    [ "$("$bin/git" --version 2>/dev/null)" = "git version $pin" ] \
        || mise install --force --shared "$cache" "conda:git@$pin" || die "cannot install git $pin"
    export PATH=$bin:$PATH
    runs_config_hooks || die "git $version ($(command -v git)) ignores the hooks of the config: it needs 2.54"
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
failures=0

# the real global config and script, under a scratch HOME
export HOME=$T/home XDG_CONFIG_HOME=$T/home/.config
export GIT_CONFIG_GLOBAL=$HOME/.gitconfig GIT_CONFIG_SYSTEM=/dev/null GIT_TERMINAL_PROMPT=0
mkdir -p "$XDG_CONFIG_HOME/git"
chezmoi --source "$repo/home" --config "$repo/ci/chezmoi.toml" --persistent-state "$T/state.boltdb" \
    execute-template <"$repo/home/dot_config/git/config.tmpl" >"$GIT_CONFIG_GLOBAL"
cp -p "$repo/home/dot_config/git/executable_tag-push-guard.sh" "$XDG_CONFIG_HOME/git/tag-push-guard.sh"
guard=$XDG_CONFIG_HOME/git/tag-push-guard.sh
[ -x "$guard" ] || die "the script is not executable in the source"

W=$T/work
O=$T/origin.git
git init -q --bare -b main "$T/seed.git"
git init -q -b main "$W"
cd "$W"
git commit -q --allow-empty -m "first commit"
git remote add origin "$O"
git tag -a v1 -m v1
git push -q "$T/seed.git" main v1
git commit -q --allow-empty -m "fix a bug"
git tag -a v2 -m v2
touch v3 # a file a glob in AGENT_TAG_PUSH would match

# every case starts from the origin holding main and v1, and the local v1 where it was
reset_origin() {
    rm -rf "$O"
    cp -R "$T/seed.git" "$O"
    git -C "$W" tag -d v3 >/dev/null 2>&1 || true
    git -C "$W" tag -f -a v1 -m v1 'HEAD~1' >/dev/null
    git -C "$W" push -q --no-verify -f origin v1
    : >"$T/repo-hook"
}
remote_refs() { git -C "$O" for-each-ref --format='%(refname) %(objectname)'; }

bad() {
    failures=$((failures + 1))
    echo "FAIL [$mode: $case_name]: $*" >&2
    sed 's/^/    /' "$T/out" >&2
}

# push [VAR=value ...] -- <git push arguments>: sets $rc
push() {
    local vars=()
    while [ "$1" != -- ]; do
        vars+=("$1")
        shift
    done
    shift
    rc=0
    env ${vars[@]+"${vars[@]}"} git "$@" >"$T/out" 2>&1 || rc=$?
}

# refused <name> <tags the message names> [VAR=value ...] -- <git arguments>
refused() {
    case_name=$1
    local tags=$2 before
    shift 2
    reset_origin
    [ -z "${PREPARE:-}" ] || eval "$PREPARE"
    before=$(remote_refs)
    push "$@"
    [ "$rc" != 0 ] || bad "the push went through"
    [ "$(remote_refs)" = "$before" ] || bad "the origin changed"
    grep -qF "AGENT_TAG_PUSH=\"$tags\"" "$T/out" || bad "the message does not offer AGENT_TAG_PUSH=\"$tags\""
    [ "$mode" != "repo hook" ] || [ -s "$T/repo-hook" ] || bad "the repo's pre-push hook did not run"
}

# allowed <name> <ref the origin must then have, or !ref it must not> [VAR=value ...] -- <git arguments>
allowed() {
    case_name=$1
    local want=$2
    shift 2
    reset_origin
    [ -z "${PREPARE:-}" ] || eval "$PREPARE"
    push "$@"
    [ "$rc" = 0 ] || bad "refused (exit $rc)"
    case $want in
        !*) ! git -C "$O" rev-parse -q --verify "${want#!}" >/dev/null || bad "${want#!} is still on the origin" ;;
        *) [ "$(git -C "$O" rev-parse -q --verify "$want")" = "$(git -C "$W" rev-parse "$want")" ] \
            || bad "$want did not arrive" ;;
    esac
}

move_v1='git tag -f -a v1 -m moved HEAD >/dev/null'
two_tags='git tag -a v3 -m v3'
agent=CLAUDECODE=1

for mode in "no repo hook" "repo hook"; do
    if [ "$mode" = "repo hook" ]; then
        printf '#!/bin/sh\ncat >>%s\n' "$T/repo-hook" >.git/hooks/pre-push
        chmod +x .git/hooks/pre-push
    else
        rm -f .git/hooks/pre-push
    fi

    refused "by name" v2 $agent -- push origin v2
    refused "AI_AGENT only" v2 AI_AGENT=some-agent -- push origin v2
    refused "a variable set to nothing" v2 CLAUDECODE= -- push origin v2
    refused "refs/tags/" v2 $agent -- push origin refs/tags/v2
    refused "tag keyword" v2 $agent -- push origin tag v2
    refused "commit to a tag" v9 $agent -- push origin HEAD:refs/tags/v9
    refused "a local ref with blanks" v9 $agent -- push origin 'HEAD^{/fix a bug}:refs/tags/v9'
    refused "--tags" v2 $agent -- push --tags origin
    refused "--follow-tags" v2 $agent -- push --follow-tags origin main
    refused "push.followTags" v2 $agent -- -c push.followTags=true push origin main
    refused "remote.origin.push" v2 $agent -- -c 'remote.origin.push=refs/tags/v2' push origin
    refused "--mirror" v2 $agent -- push --mirror origin
    refused "-d" v1 $agent -- push -d origin v1
    refused "--delete" v1 $agent -- push origin --delete v1
    refused ":tag" v1 $agent -- push origin :v1
    PREPARE=$move_v1 refused "a forced move" v1 $agent -- push -f origin v1
    PREPARE=$move_v1 refused "+refspec" v1 $agent -- push origin +refs/tags/v1
    refused "another tag named" v2 $agent AGENT_TAG_PUSH=v3 -- push origin v2
    refused "a glob named" v2 $agent 'AGENT_TAG_PUSH=v* * ?2' -- push origin v2
    refused "part of the name" v2 $agent AGENT_TAG_PUSH=v -- push origin v2
    PREPARE=$two_tags refused "one of two tags named" v3 $agent AGENT_TAG_PUSH=v2 -- push --tags origin
    PREPARE=$two_tags refused "two tags" "v2 v3" $agent -- push --tags origin

    allowed "a branch" refs/heads/main $agent -- push origin main
    allowed "a named tag" refs/tags/v2 $agent AGENT_TAG_PUSH=v2 -- push origin v2
    PREPARE=$two_tags allowed "two named tags" refs/tags/v3 $agent "AGENT_TAG_PUSH=v2 v3" -- push --tags origin
    allowed "a named deletion" '!refs/tags/v1' $agent AGENT_TAG_PUSH=v1 -- push -d origin v1
    PREPARE=$move_v1 allowed "a named move" refs/tags/v1 $agent AGENT_TAG_PUSH=v1 -- push -f origin v1
    allowed "nothing to push" refs/tags/v1 $agent -- push origin v1
    allowed "the user's tag" refs/tags/v2 -- push origin v2
    allowed "the user's --tags" refs/tags/v2 -- push --tags origin
    allowed "the user's deletion" '!refs/tags/v1' -- push -d origin v1
    PREPARE=$move_v1 allowed "the user's move" refs/tags/v1 -- push -f origin v1
done

# input git never sends: an agent is refused, the user is not stopped
mode=stdin
for line in 'refs/tags/v2' 'x y z' "refs/tags/v2 $(git rev-parse v2) v2 $(git rev-parse v2)" \
    'refs/heads/main abc refs/heads/main abc'; do
    case_name=$line
    echo "$line" | CLAUDECODE=1 "$guard" origin "$O" >"$T/out" 2>&1 && bad "an agent passed"
    echo "$line" | "$guard" origin "$O" >"$T/out" 2>&1 || bad "the user was stopped"
done
case_name="stdin that cannot be read"
CLAUDECODE=1 "$guard" origin "$O" <"$T" >"$T/out" 2>&1 && bad "an agent passed" # a directory
grep -q "cannot read the refs" "$T/out" || bad "not refused as unreadable"

# the release script, unchanged: AGENT_TAG_PUSH reaches its push through the environment
mode=release
rm -f "$W/.git/hooks/pre-push" "$W/v3"
git -C "$W" tag -d v2 >/dev/null
printf '## Git profile\n\ntags: vX.Y.Z\n' >"$W/CLAUDE.md"
git -C "$W" add CLAUDE.md
git -C "$W" commit -q -m "feat: a release to cut"
reset_origin
git -C "$W" push -q origin main
release=$repo/home/dot_config/agents/skills/makefile/templates/release.sh
case_name="release without AGENT_TAG_PUSH"
CLAUDECODE=1 bash "$release" 1.4.0 summary yes >"$T/out" 2>&1 && bad "the tag was pushed"
git -C "$O" rev-parse -q --verify refs/tags/v1.4.0 >/dev/null && bad "the tag is on the origin"
git -C "$W" tag -d v1.4.0 >/dev/null 2>&1 || bad "the script made no local tag: it failed before the push"
case_name="release with AGENT_TAG_PUSH"
CLAUDECODE=1 AGENT_TAG_PUSH=v1.4.0 bash "$release" 1.4.0 summary yes >"$T/out" 2>&1 || bad "refused"
git -C "$O" rev-parse -q --verify refs/tags/v1.4.0 >/dev/null || bad "the tag did not arrive"

if [ "$failures" != 0 ]; then
    die "$failures failure(s)"
fi
echo "tag-push-guard-test: ok (git $version)"
