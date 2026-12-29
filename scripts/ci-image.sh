#!/usr/bin/env bash
# Build the CI image (ci/Dockerfile), or push it for a release tag. Called by `make ci/image` and
# `make ci/image/push`, locally and from .gitea/workflows/ci-image.yaml.
#
#   ci-image.sh build <image>   build under <image> and print its tool versions. GH_PUBLIC_TOKEN, when set, goes in as a
#                               BuildKit secret. mise's version is the pin of the chezmoi install script.
#   ci-image.sh push <image>    push <image> as the registry's dotfiles-ci:vX.Y.Z, for the tag in GITHUB_REF. Needs
#                               REGISTRY_USER and REGISTRY_TOKEN. Refuses a version the registry already has: version
#                               tags never move.
set -euo pipefail

PIN_FILE=home/.chezmoiscripts/run_before_01-install-mise.sh.tmpl
REGISTRY=git.chenantunez.com
REPOSITORY=cwchen-twn/dotfiles-ci

die() {
    echo "ci-image: $*" >&2
    exit 1
}

build() {
    local image=$1 pin args
    pin=$(sed -n 's/^MISE_VERSION=//p' "$PIN_FILE") || die "cannot read $PIN_FILE"
    [[ "$pin" =~ ^\"([0-9]+\.[0-9]+\.[0-9]+)\"$ ]] \
        || die "$PIN_FILE: expected exactly one line MISE_VERSION=\"X.Y.Z\", got '$pin'"
    # --pull: the runners never pull by themselves, so a cached debian:forky would be used
    args=(--pull --platform linux/amd64 -f ci/Dockerfile --build-arg "MISE_VERSION=${BASH_REMATCH[1]}" -t "$image")
    # --no-cache for a release: the runner keeps its build cache, and a cached apt layer would put old packages in a new
    # version. PR builds share the cached layers, as each run's image stays on the runner.
    if [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
        args+=(--no-cache)
    fi
    if [[ -n "${GH_PUBLIC_TOKEN:-}" ]]; then
        args+=(--secret "id=gh_token,env=GH_PUBLIC_TOKEN")
    fi
    DOCKER_BUILDKIT=1 docker build "${args[@]}" .
    # what the image holds, in the log
    docker run --rm --network none -w /opt/ci "$image" sh -ec \
        'mise --version; mise ls --current; node --version; ansible --version; ansible-lint --version'
}

# Jobs on this daemon would run in a local version that was never published, so a push that fails or is interrupted
# stops uploading and drops that name (a SIGKILL can't be caught). The build's own name keeps the image.
target=''
drop_target() {
    local push_pid
    trap '' HUP INT TERM # a second signal must not end the cleanup
    push_pid=$(jobs -p)
    [[ -z "$push_pid" ]] || kill "$push_pid" 2>/dev/null || true
    docker image rm "$target" || echo "ci-image: $target may still be on this daemon, unpublished" >&2
    wait || true # last, as a client that is slow to stop must not hold up the removal
}

push() {
    local image=$1 ref=${GITHUB_REF:-} version token status
    version=${ref#refs/tags/}
    [[ "$ref" == "refs/tags/$version" && "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] \
        || die "push needs GITHUB_REF=refs/tags/vX.Y.Z, got '$ref'"
    [[ -n "${REGISTRY_USER:-}" && -n "${REGISTRY_TOKEN:-}" ]] || die "REGISTRY_USER and REGISTRY_TOKEN must be set"
    # they are quoted into curl's config on stdin, which keeps them out of the process list
    case "$REGISTRY_USER$REGISTRY_TOKEN" in
        *[\"\\]* | *$'\n'*) die "REGISTRY_USER or REGISTRY_TOKEN holds a quote, backslash or newline" ;;
    esac
    target=$REGISTRY/$REPOSITORY:$version

    token=$(printf 'user = "%s:%s"\n' "$REGISTRY_USER" "$REGISTRY_TOKEN" \
        | curl -fsS --retry 3 --config - \
            "https://$REGISTRY/v2/token?service=container_registry&scope=repository:$REPOSITORY:pull" \
        | jq -er .token) || die "no registry token: check REGISTRY_USER and REGISTRY_TOKEN"
    # 200: the version exists. 404: it doesn't. Anything else is an error, never read as "not there".
    status=$(printf 'header = "Authorization: Bearer %s"\n' "$token" \
        | curl -sS --retry 3 --config - --head -o /dev/null -w '%{http_code}' \
            -H 'Accept: application/vnd.oci.image.index.v1+json' \
            -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
            -H 'Accept: application/vnd.docker.distribution.manifest.list.v2+json' \
            -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
            "https://$REGISTRY/v2/$REPOSITORY/manifests/$version") || die "cannot ask the registry for $target"
    case "$status" in
        404) ;;
        200) die "$target already exists; version tags never move, tag the next version" ;;
        *) die "the registry answered HTTP $status for $target; not pushing" ;;
    esac

    printf '%s' "$REGISTRY_TOKEN" | docker login "$REGISTRY" -u "$REGISTRY_USER" --password-stdin
    trap drop_target EXIT # bash runs it on INT and TERM too
    docker tag "$image" "$target"
    # in the background, so that the trap can stop it: a push that outlived this script could still publish
    docker push "$target" &
    wait $! || die "the push of $target failed; look in the registry before a rerun, it may have arrived"
    trap - EXIT
    echo "pushed $target"
}

[[ $# -eq 2 && -n "$2" ]] || die "usage: ci-image.sh build|push <image>"
cd "$(dirname "$0")/.."
case "$1" in
    build) build "$2" ;;
    push) push "$2" ;;
    *) die "usage: ci-image.sh build|push <image>" ;;
esac
