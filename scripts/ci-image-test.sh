#!/usr/bin/env bash
# scripts/ci-image.sh against a fake docker and curl (the token body and the 200/404 answers are Gitea's registry's):
# it reads exactly one well-formed mise pin, keeps the token out of the arguments, pushes only a new vX.Y.Z tag, and
# fails loud on anything it can't read.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pin_file=home/.chezmoiscripts/run_before_01-install-mise.sh.tmpl
mkdir -p "$tmp/bin" "$tmp/tree/scripts" "$tmp/tree/home/.chezmoiscripts"
cp "$repo/scripts/ci-image.sh" "$tmp/tree/scripts/"
cat >"$tmp/bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "docker $*" >>"$CALLS"
[[ "$1" != push ]] || { [[ -z "${PUSH_HANGS:-}" ]] || { echo $$ >"$PUSH_HANGS"; exec sleep 20; }; exit "${PUSH_RC:-0}"; }
FAKE
cat >"$tmp/bin/curl" <<'FAKE'
#!/usr/bin/env bash
echo "curl $*" >>"$CALLS"
cat >/dev/null
case "$*" in
    */v2/token*) echo '{"token":"fake-bearer"}' ;;
    *) printf '%s' "$STATUS" ;;
esac
FAKE
chmod +x "$tmp/bin/docker" "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH" CALLS="$tmp/calls"
unset GH_PUBLIC_TOKEN GITHUB_REF REGISTRY_USER REGISTRY_TOKEN

fail=0
check() { # <description> <condition...>
    local what=$1
    shift
    "$@" && return 0
    echo "FAIL: $what" >&2
    cat "$tmp/out" "$CALLS" >&2
    fail=1
}
run() { # <args...>: exit status in $rc, output in $tmp/out, docker calls in $CALLS
    : >"$CALLS"
    rc=0
    "$tmp/tree/scripts/ci-image.sh" "$@" >"$tmp/out" 2>&1 || rc=$?
}
called() { grep -q -- "$1" "$CALLS"; }
not_running() { ! kill -0 "$1" 2>/dev/null; }
not_called() { ! grep -q -- "$1" "$CALLS"; }

# the repo's own pin file is readable
cp "$repo/$pin_file" "$tmp/tree/$pin_file"
run build img:local
check "the repo's pin builds" test "$rc" = 0
check "the build pulls and passes the pin" called '--pull --platform linux/amd64 .*--build-arg MISE_VERSION=[0-9]'
check "no secret without a token" not_called '--secret'
check "a local build uses the cache" not_called '--no-cache'
GITHUB_REF=refs/pull/1/head run build img:local
check "a PR build uses the cache" not_called '--no-cache'
GITHUB_REF=refs/tags/v1.2.3 run build img:local
check "a tag's build ignores the runner's cache" called '^docker build .*--no-cache'

GH_PUBLIC_TOKEN=ghp_fake run build img:local
check "a token goes in as a secret" called '--secret id=gh_token,env=GH_PUBLIC_TOKEN'
check "the token is in no argument" not_called 'ghp_fake'

for pin in '' 'MISE_VERSION="v2026.1.2"' 'MISE_VERSION=2026.1.2' 'MISE_VERSION="2026.1.2" # x' \
    $'MISE_VERSION="2026.1.2"\nMISE_VERSION="2026.1.3"'; do
    printf '%s\n' "$pin" >"$tmp/tree/$pin_file"
    run build img:local
    check "the pin '$pin' is refused" test "$rc" != 0
    check "no build for the pin '$pin'" not_called '^docker '
done
rm "$tmp/tree/$pin_file"
run build img:local
check "a missing pin file is refused" test "$rc" != 0

export REGISTRY_USER=u REGISTRY_TOKEN=secret-token
target=git.chenantunez.com/cwchen-twn/dotfiles-ci:v1.2.3
for ref in '' refs/heads/main refs/heads/v1.2.3 v1.2.3 refs/tags/v1.2 refs/tags/v1.2.3-rc1 'refs/tags/v1.2.3;id'; do
    STATUS=404 GITHUB_REF=$ref run push img:run-1
    check "the ref '$ref' is refused" test "$rc" != 0
    check "nothing pushed for '$ref'" not_called '^docker '
done
for status in 200 401 500 000; do
    STATUS=$status GITHUB_REF=refs/tags/v1.2.3 run push img:run-1
    check "HTTP $status refuses" test "$rc" != 0
    check "HTTP $status pushes nothing" not_called '^docker '
done
STATUS=404 GITHUB_REF=refs/tags/v1.2.3 run push img:run-1
check "a new version is pushed" test "$rc" = 0
check "it is tagged from this run's image" called "docker tag img:run-1 $target"
check "only that tag is pushed" test "$(grep -c '^docker push ' "$CALLS")" = 1
check "that tag is pushed" called "docker push $target"
check "a published version keeps its name" not_called '^docker image rm'
check "both registry requests are seen" test "$(grep -c '^curl ' "$CALLS")" = 2
check "the registry token is in no argument" not_called 'secret-token'
check "the bearer token is in no argument" not_called 'fake-bearer'
STATUS=404 PUSH_RC=1 GITHUB_REF=refs/tags/v1.2.3 run push img:run-1
check "a failed push fails" test "$rc" != 0
check "a failed push drops the published name" called "^docker image rm $target\$"
check "a failed push keeps the run's image" not_called '^docker image rm img:run-1'

: >"$CALLS"
STATUS=404 PUSH_HANGS="$tmp/push.pid" GITHUB_REF=refs/tags/v1.2.3 \
    "$tmp/tree/scripts/ci-image.sh" push img:run-1 >"$tmp/out" 2>&1 &
pid=$!
for _ in {1..100}; do
    [[ -s "$tmp/push.pid" ]] && break
    sleep 0.1
done
start=$SECONDS rc=0
kill -TERM "$pid"
wait "$pid" || rc=$?
check "an interrupted push fails" test "$rc" = 143
check "an interrupted push stops at once" test $((SECONDS - start)) -lt 10
check "the push itself had started" test -s "$tmp/push.pid"
check "an interrupted push uploads no further" not_running "$(cat "$tmp/push.pid")"
check "an interrupted push drops the published name" called "^docker image rm $target\$"

[[ "$fail" = 0 ]] || exit 1
echo "ci-image: ok"
