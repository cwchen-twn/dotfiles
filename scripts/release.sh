#!/usr/bin/env bash
# Tag a release: make release version=X.Y.Z summary="<one sentence>" [confirm=yes]
#
# From the makefile skill's templates/release.sh. It differs because a version here is the CI image: Renovate's
# chore(deps): commits are what it ships, so they are listed, and a tag without any new commit is allowed (a rebuild
# picks up newer apt packages). It only makes the tag: the pushed tag starts CI, which builds and publishes the image.
#
# Without confirm=yes it only prints the tag message (a preview). With confirm=yes it creates the annotated
# tag vX.Y.Z on HEAD and pushes it. Refuses unless HEAD is a clean main in sync with origin and the tag is new:
# tags are never moved.
set -euo pipefail

version="${1:-}"
summary="${2:-}"
confirm="${3:-}"

usage() {
    echo 'usage: make release version=X.Y.Z summary="<what this release delivers>" [confirm=yes]' >&2
    exit 1
}
die() {
    echo "release: $*" >&2
    exit 1
}

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
[[ -n "$summary" ]] || usage
tag="v$version"

grep -Eqs '^tags:[[:space:]]*vX\.Y\.Z' CLAUDE.md AGENTS.md \
    || die "the Git profile (CLAUDE.md or AGENTS.md) does not set 'tags: vX.Y.Z'"
[[ "$(git branch --show-current)" == main ]] || die "release from main only"
[[ -z "$(git status --porcelain)" ]] || die "working tree not clean"
git fetch --quiet --tags origin main
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not in sync with origin/main"
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null \
    || [[ -n "$(git ls-remote --tags origin "refs/tags/$tag")" ]]; then
    die "$tag already exists; tags are never moved, pick the next version"
fi

previous="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
range="${previous:+$previous..}HEAD"

# One line per commit, grouped like GoReleaser's changelog (Features / Fixes / Other), so `release: page`
# and `release: goreleaser` notes read the same. docs: is left out.
features="" fixes="" other=""
while IFS= read -r subject; do
    case "$subject" in
        feat:* | feat\(*\):* | feat!:* | feat\(*\)!:*) features+="- $subject"$'\n' ;;
        fix:* | fix\(*\):* | fix!:* | fix\(*\)!:*) fixes+="- $subject"$'\n' ;;
        docs:* | docs\(*\):*) ;;
        *) other+="- $subject"$'\n' ;;
    esac
done < <(git log --no-merges --reverse --format='%s' "$range")

message="$summary"$'\n'
[[ -z "$features" ]] || message+=$'\n'"Features:"$'\n\n'"$features"
[[ -z "$fixes" ]] || message+=$'\n'"Fixes:"$'\n\n'"$fixes"
[[ -z "$other" ]] || message+=$'\n'"Other:"$'\n\n'"$other"

echo "$tag (changes since ${previous:-the first commit}):"
echo
echo "$message"

if [[ "$confirm" != yes ]]; then
    echo "preview only: rerun with confirm=yes to tag and push $tag (the push starts the release CI)"
    exit 0
fi

# --cleanup=whitespace: the default drops a line that starts with "#"
git tag -a "$tag" --cleanup=whitespace -F - <<<"$message"
# a tag left behind by a failed push would be the next release's "previous", and hide the changes from its message
git push origin "$tag" || {
    git tag -d "$tag"
    die "the push of $tag failed; if it did reach origin, a rerun says that it exists"
}
echo "pushed $tag: watch the tag's CI runs and report the result (git-flow)"
