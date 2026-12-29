#!/usr/bin/env bash
# pre-push hook for every repo ([hook "tag-push-guard"] in ~/.config/git/config, git 2.54+): an agent publishes,
# moves or deletes a tag on a remote only when AGENT_TAG_PUSH names it. It reads the refs git is about to send, so
# every spelling of the push counts (--tags, --follow-tags, --mirror, -d, :tag, push config). The user's own pushes
# (no CLAUDECODE, no AI_AGENT) are never touched. It stops accidents, not a bypass: `git push --no-verify` skips it,
# and a forge's API doesn't pass it.
#
# stdin: "<local ref> <local sha> <remote ref> <remote sha>" per ref, none when there is nothing to push.
# Bash 3.2 (macOS).
set -uo pipefail

# read all of stdin whoever pushes
input=$(cat)
read_status=$?

[[ -z ${CLAUDECODE+set} && -z ${AI_AGENT+set} ]] && exit 0

refuse() {
    echo "tag-push-guard: $*" >&2
    exit 1
}
[[ $read_status == 0 ]] || refuse "cannot read the refs being pushed: refusing"

# read -a splits on blanks without globbing
allowed=()
read -r -d '' -a allowed <<<"${AGENT_TAG_PUSH:-}"

sha='^([0-9a-f]{40}|[0-9a-f]{64})$'
refused=()
while IFS= read -r line; do
    [[ -n $line ]] || continue
    fields=()
    read -r -a fields <<<"$line"
    n=${#fields[@]}
    # counted from the end: the local ref can hold blanks (HEAD^{/fix a bug}), the other three can't
    { ((n >= 4)) && [[ ${fields[n - 1]} =~ $sha && ${fields[n - 2]} == refs/* && ${fields[n - 3]} =~ $sha ]]; } \
        || refuse "cannot read the pushed ref line '$line': refusing"
    ref=${fields[n - 2]}
    [[ $ref == refs/tags/* ]] || continue
    tag=${ref#refs/tags/}
    named=
    if ((${#allowed[@]})); then
        for a in "${allowed[@]}"; do
            [[ $tag == "$a" ]] && named=1
        done
    fi
    [[ -n $named ]] || refused+=("$tag")
done <<<"$input"

((${#refused[@]})) || exit 0
refuse "an agent's push of the tag(s) ${refused[*]} is refused: nothing was pushed.
A pushed tag can start a release or a deploy. Only if the user asked in the chat for these tags to be pushed, moved
or deleted, run the push again with AGENT_TAG_PUSH=\"${refused[*]}\". Otherwise tell the user and leave the tags."
